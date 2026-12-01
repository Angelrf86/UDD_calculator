# Contains re-useable buffers for the simulation
struct LaueSimBuffers{ComplexVec, ComplexTensor, FloatVec, Plan}
    R_00_S0::ComplexTensor
    R_0H_S0::ComplexTensor
    r_s_g::ComplexTensor
    scratch::ComplexTensor
    ifftplan::Plan

    Gaussian_kx::ComplexVec
    Gaussian_ky::ComplexVec
    k0_Theta::FloatVec
end

function LaueSimBuffers(shape; ArrayT=CuArray, ComplexT=ComplexF64, FloatT=Float64)
    R_00_S0 = ArrayT{ComplexT, 3}(undef, shape)
    R_0H_S0 = similar(R_00_S0)
    r_s_g = similar(R_00_S0)
    scratch = similar(R_00_S0)
    ifftplan = plan_ifft(r_s_g)

    Gaussian_kx = ArrayT{ComplexT, 1}(undef, shape[1])
    Gaussian_ky = ArrayT{ComplexT, 1}(undef, shape[2])
    k0_Theta = ArrayT{FloatT, 1}(undef, shape[3])

    buffers = LaueSimBuffers(R_00_S0, R_0H_S0, r_s_g,
                         scratch, ifftplan,
                         Gaussian_kx, Gaussian_ky, k0_Theta)
end

struct BraggSimBuffers{ComplexVec, ComplexTensor, ComplexBraggTensor, FloatVec, FloatTensor, Plan}
    R_00_S0::ComplexTensor
    R_0H_S0::ComplexTensor
    r_s_g::ComplexTensor
    scratch::ComplexTensor
    M::ComplexBraggTensor
    # log(det(M)), accumulated over the layers (adjusted for the per-layer
    # rescaling of M, see compute_M_bragg!())
    log_det_M::ComplexTensor
    alfa::FloatTensor
    ifftplan::Plan

    Gaussian_kx::ComplexVec
    Gaussian_ky::ComplexVec
    k0_Theta::FloatVec
end

function BraggSimBuffers(shape, bragg_matrix_shape; ArrayT=CuArray, ComplexT=ComplexF64, FloatT=Float64)
    R_00_S0 = ArrayT{ComplexT, 3}(undef, shape)
    R_0H_S0 = similar(R_00_S0)
    r_s_g = similar(R_00_S0)
    scratch = similar(R_00_S0)

    M = similar(R_00_S0, bragg_matrix_shape)
    fill!(M, zero(ComplexT))
    M_tmp = similar(M)
    fill!(M_tmp, one(ComplexT))
    log_det_M = similar(R_00_S0)

    alfa = ArrayT{FloatT, 3}(undef, shape)
    ifftplan = plan_ifft(r_s_g)

    Gaussian_kx = ArrayT{ComplexT, 1}(undef, shape[1])
    Gaussian_ky = ArrayT{ComplexT, 1}(undef, shape[2])
    k0_Theta = ArrayT{FloatT, 1}(undef, shape[3])

    buffers = BraggSimBuffers(R_00_S0, R_0H_S0, r_s_g, scratch, M, log_det_M,
                              alfa, ifftplan,
                              Gaussian_kx, Gaussian_ky, k0_Theta)
end

const default_buffers = Ref{Union{LaueSimBuffers, BraggSimBuffers}}()

# Per-layer constants for laue_layers!(), precomputed on the host. With
# kz = sqrt(k0_Theta^2 - kx^2 - ky^2), the deviation parameter of a layer is
#   y = u * ky + v * kz + w
# (y = 0.5 * (b * alfa + Chi_0_Cx * (1 - b)) with alfa from compute_alfa!()).
struct LaueLayer{T <: AbstractFloat}
    u::T
    v::T
    # Half the phase factor, k0_Bragg / gam_0 * Thickness / 2
    hk::T
    w::Complex{T}
    q::Complex{T}
    # im * hk * Chi_0_Cx
    a0::Complex{T}
    # Chi_h_n_Cx * P, and q / (Chi_h_n_Cx * P)
    Cinv::Complex{T}
    qC::Complex{T}
end

# cos(z) and sin(z) for complex z = a + ib, from the real sincos(a), cosh(b) and
# sinh(b), which map to CUDA's libdevice functions on the GPU. Base's complex
# cos() and sin() each compute all of these separately, and are much slower
# in the kernel.
@inline function complex_cos_sin(z::Complex)
    a, b = reim(z)
    sa, ca = sincos(a)
    ch, sh = cosh(b), sinh(b)
    return Complex(ca * ch, -sa * sh), Complex(sa * ch, ca * sh)
end

# Backend for laue_layers!(). Base's sqrt(::Complex) is too big for Julia's
# inliner, and in a CUDA kernel the non-inlined call is about twice as slow
# (it returns its result through local memory). With always_inline=true the GPU
# compiler inlines everything into the kernel, which makes the whole Laue
# simulation ~1.4x faster. Other backends are used as they are.
inlining_backend(backend) = backend
inlining_backend(::CUDACore.CUDABackend) = CUDACore.CUDABackend(; always_inline=true)

# Transfer-matrix recursion through the layers first_layer:last_layer for every
# element (kx, ky, energy step) of R_00_S0/R_0H_S0. The amplitudes stay in
# registers for all layers of the launch, so there's only one read and write
# of R_00_S0/R_0H_S0 per launch rather than per layer.
#
# The layer matrix in terms of s = sqrt(q + y^2), phi = hk * s,
# E = exp(im * hk * (Chi_0_Cx - y)), C = 1 / (Chi_h_n_Cx * P) and
# S = sin(phi) / s is:
#   E * [cos(phi) - im*y*S   -im*S/C           ]
#       [-im*q*C*S           cos(phi) + im*y*S ]
# This is the same as the original expression with R1/R2 and exp(X1/X2), but
# doesn't depend on the sign of s and is better conditioned for small s. The
# scalar factor E is accumulated as a sum of logs and applied once at the end.
@kernel function laue_layers!(R_00_S0, R_0H_S0,
                              @Const(layers), @Const(K2),
                              @Const(kx_array), @Const(ky_array),
                              first_layer, last_layer)
    I = @index(Global, Cartesian)
    kx = @inbounds kx_array[I[1]]
    ky = @inbounds ky_array[I[2]]
    it = I[3]
    r2 = kx * kx + ky * ky

    T = eltype(R_00_S0)
    if first_layer == 1
        R00 = one(T)
        R0H = zero(T)
    else
        R00 = @inbounds R_00_S0[I]
        R0H = @inbounds R_0H_S0[I]
    end
    logE = zero(T)

    for l in first_layer:last_layer
        p = @inbounds layers[l]
        kz = sqrt(@inbounds(K2[l, it]) - r2)
        y = p.w + (p.u * ky + p.v * kz)

        s = sqrt(p.q + y * y)
        cphi, sphi = complex_cos_sin(p.hk * s)
        # sin(phi) / s, with the limit hk for s -> 0
        # (multiplying by conj(s) / abs2(s) rather than dividing by s avoids
        # Base's slower complex division)
        abs2_s = abs2(s)
        S = iszero(abs2_s) ? T(p.hk) : sphi * conj(s) * (1 / abs2_s)
        logE += p.a0 - im * p.hk * y

        iyS = im * y * S
        iS = im * S
        new00 = (cphi - iyS) * R00 - (iS * p.Cinv) * R0H
        new0H = (cphi + iyS) * R0H - (iS * p.qC) * R00
        R00 = new00
        R0H = new0H
    end

    E = exp(logE)
    @inbounds R_00_S0[I] = E * R00
    @inbounds R_0H_S0[I] = E * R0H
end

@kernel function compute_M_bragg!(i_layers, end_layer, b, @Const(alfa), Chi_0_Cx, q, Thickness,
                                  Chi_0_factor, Chi_h_n_factor, k0_Bragg_gam_factor,
                                  # These arguments will be modified
                                  M, log_det_M)
    i = @index(Global, Cartesian)

    y_i = 0.5 * (b * alfa[i] + Chi_0_factor)
    # complex() so that we get the imaginary root rather than NaN when q + y^2
    # is a negative real number. That happens inside the Darwin band when
    # absor=false (real susceptibilities), because q < 0 in Bragg geometry.
    q_y_sqrt_i = sqrt(complex(q + y_i^2))

    R2_i = (-y_i - q_y_sqrt_i) * Chi_h_n_factor
    R1_i = (-y_i + q_y_sqrt_i) * Chi_h_n_factor

    x_1 = 0.5 * (Chi_0_Cx + (-y_i + q_y_sqrt_i))
    x_2 = 0.5 * (Chi_0_Cx + (-y_i - q_y_sqrt_i))
    logX1_i = 1im * k0_Bragg_gam_factor * x_1 * Thickness
    logX2_i = 1im * k0_Bragg_gam_factor * x_2 * Thickness

    # Inside the Darwin band one of the modes grows exponentially with depth,
    # and for thick crystals (~2 mm for Si 220 at 9 keV) its exponential
    # overflows. So we divide this layer's matrix by the larger of the two
    # exponentials, c = exp(logX_scale), which keeps the entries of M of order
    # 1. That doesn't change R_0H = -M21/M22, but see below for R_00.
    logX_scale = real(logX1_i) >= real(logX2_i) ? logX1_i : logX2_i
    expX1_i = exp(logX1_i - logX_scale)
    expX2_i = exp(logX2_i - logX_scale)

    # The forward amplitude is det(M) / M22 (see bragg_strain()). The
    # determinant of the unscaled layer matrix is exp(logX1_i + logX2_i), and
    # the determinant of the product is the product of the determinants.
    # Dividing the layer matrix by c divides M22 by c but det(M) by c^2, so to
    # get the right ratio with the scaled M22 we accumulate log(det / c) =
    # logX1_i + logX2_i - logX_scale, i.e. the log of the smaller exponential.
    log_det_previous = i_layers == end_layer ? zero(eltype(log_det_M)) : log_det_M[i]
    log_det_M[i] = log_det_previous + logX1_i + logX2_i - logX_scale

    # Multiplication is faster than division, so we take the reciprocal of
    # the difference here and multiply with that instead of doing divisions
    # by the difference.
    R_diff_recip = 1 / (R2_i - R1_i)
    M_11 = (R2_i * expX1_i - R1_i * expX2_i) * R_diff_recip
    M_12 = (expX2_i - expX1_i)               * R_diff_recip
    M_21 = R1_i * R2_i * (expX1_i - expX2_i) * R_diff_recip
    M_22 = (R2_i * expX2_i - R1_i * expX1_i) * R_diff_recip

    M_previous = if i_layers == end_layer
        # Identity matrix
        SMatrix{2, 2, eltype(M)}(LA.I)
    else
        # Build from scalars rather than a view, which would need a runtime
        # size check that the POCL (CPU) backend can't compile.
        SMatrix{2, 2}(M[1, 1, i], M[2, 1, i], M[1, 2, i], M[2, 2, i])
    end
    M[1, 1, i] = M_previous[1, 1] * M_11 + M_previous[1, 2] * M_21
    M[1, 2, i] = M_previous[1, 1] * M_12 + M_previous[1, 2] * M_22
    M[2, 1, i] = M_previous[2, 1] * M_11 + M_previous[2, 2] * M_21
    M[2, 2, i] = M_previous[2, 1] * M_12 + M_previous[2, 2] * M_22
end

@kernel function compute_alfa!(@Const(Matrix_Bragg),
                               @Const(kx_array), @Const(ky_array), @Const(k0_Theta),
                               m_d, alfa_strain_constant,
                               d_hkl_factor, k0_Bragg_factor,
                               alfa)
    # The shape of alfa is (x, y, t)
    i = @index(Global, Cartesian)
    x = @inbounds kx_array[i[1]]
    y = @inbounds ky_array[i[2]]
    t = @inbounds k0_Theta[i[3]]

    kz0_i = sqrt(t^2 - y^2 - x^2)
    k0_beam_j1 = @inbounds Matrix_Bragg[1, 1] * x + Matrix_Bragg[1, 2] * y + Matrix_Bragg[1, 3] * kz0_i
    k0_beam_j2 = @inbounds Matrix_Bragg[2, 1] * x + Matrix_Bragg[2, 2] * y + Matrix_Bragg[2, 3] * kz0_i
    k0_beam_j3 = @inbounds Matrix_Bragg[3, 1] * x + Matrix_Bragg[3, 2] * y + Matrix_Bragg[3, 3] * kz0_i

    alfa_beam_i = (@inbounds m_d[1] * k0_beam_j1 +
        @inbounds m_d[2] * k0_beam_j2 +
        @inbounds m_d[3] * k0_beam_j3) / 2 / pi

    @inbounds alfa[i] = (2alfa_beam_i + d_hkl_factor) * k0_Bragg_factor + alfa_strain_constant
end

@kernel function precompute_r_s_g!(r_s_g,
                                   @Const(R_0H_S0), @Const(Gaussian_kx), @Const(Gaussian_ky),
                                   @Const(k0_Theta), k0, sigk)
    i = @index(Global, Cartesian)
    x = @inbounds Gaussian_kx[i[1]]
    y = @inbounds Gaussian_ky[i[2]]
    t = @inbounds k0_Theta[i[3]]

    Gaussian_k = exp(-0.5 * (t - k0)^2 / sigk^2)
    Gaussian_K_3D = x * y * Gaussian_k

    @inbounds r_s_g[i] = R_0H_S0[i] * Gaussian_K_3D
end

@kernel function compute_k0_theta!(k0_Theta,
                                   N_Step, Theta_Initial, Steps_De_Theta,
                                   Ang_asy, d_hkl)
    i = @index(Global, Linear)

    Theta_De = Theta_Initial + (Steps_De_Theta * i)
    Theta = Theta_De * pi / 180 - Ang_asy #Back to rad

    # Calculation of the Energy for each angle
    WaveL = 2 * d_hkl * sin(Theta)

    @inbounds k0_Theta[i] = 2 * pi / WaveL
end

# Note: this runs on GPUs by default. Change it to run on CPUs by passing
# `ArrayT=Array` to the function.
function laue_strain(
    Energy_Bragg,
    hkl,
    DWF, sf,
    absor,
    Range_E_neg, Range_E_pos,
    Polarization,
    Ang_asy_Deg_strain, pulse,
    N_Step,
    beam,
    crystal_orientation;
    # This value should be in radians
    delta_theta_manual=0,
    ArrayT=CuArray,
    max_layers=Inf,
    plane::Union{Vector{Symbol}, Symbol}=[:forward, :diffracted],
    layers_per_launch=32,
    buffers_ref=default_buffers, progressbar=true)
    if plane isa Symbol
        plane = [plane]
    end

    # Perpendicular to the surface (100)
    strain_per = pulse.ISD_a

    # Parallel to surface (100)
    strain_par = pulse.ISD_b + pulse.ISD_c

    a_par_strain = sf.a_Par .+ pulse.ISD_a
    b_par_strain = sf.b_Par .+ pulse.ISD_b
    c_par_strain = sf.c_Par .+ pulse.ISD_c

    # Wave Length Bragg
    WaveL_Bragg = h_planck * c_light / Energy_Bragg #m
    k0 = 2 * pi / WaveL_Bragg
    sigk = rho * k0

    layers = length(pulse.thickness_strain) # number of layers

    # Structure factors
    i_F0 = sf.F0
    i_FH = sf.FH
    i_F_H = sf.F_H

    # Asymmetry
    i_Ang_asy_Deg = Ang_asy_Deg_strain

    output_shape = (length(beam.kx_array), length(beam.ky_array), N_Step)

    if (!isassigned(buffers_ref)
        || !(buffers_ref[] isa LaueSimBuffers)
        || size(buffers_ref[].R_00_S0) != output_shape
        || !(buffers_ref[].R_00_S0 isa ArrayT))
        buffers_ref[] = LaueSimBuffers(output_shape; ArrayT)
    end

    buffers = buffers_ref[]

    copy!(buffers.Gaussian_kx, beam.Gaussian_kx)
    copy!(buffers.Gaussian_ky, beam.Gaussian_ky)

    backend = KA.get_backend(buffers.R_00_S0)
    layers_kernel! = laue_layers!(inlining_backend(backend))
    r_s_g_kernel! = precompute_r_s_g!(backend)

    end_layer = Int(min(layers, max_layers))

    # Precompute the per-layer constants on the host. K2[l, i] is k0_Theta^2
    # for layer l and energy step i.
    layer_params = Vector{LaueLayer{Float64}}(undef, end_layer)
    K2 = Matrix{Float64}(undef, end_layer, N_Step)
    k0_Theta = Vector{Float64}(undef, N_Step)
    i_Theta = 1:N_Step

    for i_layers in 1:end_layer
        #Crystal parameters
        Thickness = pulse.thickness_strain[i_layers] * 1e-6

        #Expansion of the unit cell
        i_a_Par = a_par_strain[i_layers]
        i_b_Par = b_par_strain[i_layers]
        i_c_Par = c_par_strain[i_layers]

        d_hkl= 10^-10 / sqrt((hkl.h / i_a_Par)^2 +
            (hkl.k / i_b_Par)^2 +
            (hkl.l / i_c_Par)^2)

        #Trying minimize the effects of exp
        r_e_over_V = 2.8179403267e15 / (i_a_Par*i_b_Par*i_c_Par)

        #Calculation of the permeability
        absor_F0 = absor ? sf.F0 : abs(sf.F0)
        absor_FH = absor ? sf.FH : abs(sf.FH)
        absor_F_H = absor ? sf.F_H : abs(sf.F_H)
        Chi_0_Cx   = r_e_over_V * WaveL_Bragg^2 * absor_F0  / pi
        Chi_h_Cx   = r_e_over_V * WaveL_Bragg^2 * absor_FH  / pi * DWF
        Chi_h_n_Cx = r_e_over_V * WaveL_Bragg^2 * absor_F_H / pi * DWF

        #Beam properties
        k0_Bragg = 2 * pi / WaveL_Bragg

        Theta_Bragg = asin(WaveL_Bragg / (2 * d_hkl)) + delta_theta_manual

        #Definition polarization and Asymmetry
        P = Polarization === :p ? cos(2 * Theta_Bragg) : 1.0

        Ang_asy = Ang_asy_Deg_strain * pi / 180

        #Cosine directers
        gam_0 = sin(pi/2 - Theta_Bragg + Ang_asy)
        gam_H = sin(pi/2 + Theta_Bragg - Ang_asy)

        b = gam_0 / gam_H

        m_d = (0, cos(Ang_asy)/d_hkl, sin(Ang_asy)/d_hkl)

        q = b * Chi_h_Cx * Chi_h_n_Cx * abs(P)^2

        #Range work
        #In case there is assymetry
        Theta_Bragg_Asy = Theta_Bragg + Ang_asy

        WaveL_Bragg_neg = h_planck*c_light / (Energy_Bragg - Range_E_neg) #m
        WaveL_Bragg_pos = h_planck*c_light / (Energy_Bragg + Range_E_pos) #

        Theta_Bragg_neg = asin(WaveL_Bragg_neg / (2*d_hkl)) + Ang_asy
        Theta_Bragg_pos = asin(WaveL_Bragg_pos / (2*d_hkl)) + Ang_asy

        Range_De_neg = Theta_Bragg_neg * 180 / pi #to Deg
        Range_De_pos = Theta_Bragg_pos * 180 / pi #to deg

        Theta_Initial = Range_De_neg
        Steps_De_Theta = (Range_De_pos - Range_De_neg) / N_Step

        if crystal_orientation ##+ diffraction
            Matrix_Bragg = [[1 0                    0]
                            [0 cos(Theta_Bragg_Asy) -sin(Theta_Bragg_Asy)]
                            [0 sin(Theta_Bragg_Asy) cos(Theta_Bragg_Asy)]]
        else  ##- diffraction
            Matrix_Bragg = [[-1 0                    0]
                            [0 -cos(Theta_Bragg_Asy) -sin(Theta_Bragg_Asy)]
                            [0 sin(Theta_Bragg_Asy)  -cos(Theta_Bragg_Asy)]]
        end

        Theta = @. (Theta_Initial + (Steps_De_Theta * i_Theta)) * pi / 180 - Ang_asy #Back to rad

        #Calculation of the Energy for each angle
        @. k0_Theta = 2 * pi / (2 * d_hkl * sin(Theta))
        @views @. K2[i_layers, :] = k0_Theta^2

        # Both perpendicular and parallel strain
        if all(Theta .> Theta_Bragg)
            alfa_strain_constant = (sin(Ang_asy)^2 * tan(Theta_Bragg) - sin(Ang_asy) * cos(Ang_asy)) * strain_per[i_layers] +
                                   (cos(Ang_asy)^2 * tan(Theta_Bragg) - sin(Ang_asy) * cos(Ang_asy)) * strain_par[i_layers]
        else
            alfa_strain_constant = (sin(Ang_asy)^2 * tan(Theta_Bragg) + sin(Ang_asy) * cos(Ang_asy)) * strain_per[i_layers] +
                                   (cos(Ang_asy)^2 * tan(Theta_Bragg) + sin(Ang_asy) * cos(Ang_asy)) * strain_par[i_layers]
        end

        d_hkl_factor = 1 / d_hkl^2
        k0_Bragg_factor = 4pi^2 / k0_Bragg^2

        # alfa (see compute_alfa!()) is
        #   (2 * alfa_beam + d_hkl_factor) * k0_Bragg_factor + alfa_strain_constant
        # with alfa_beam = (m_d' * Matrix_Bragg * [kx, ky, kz]) / 2pi, and
        # y = 0.5 * (b * alfa + Chi_0_Cx * (1 - b)). The kx coefficient of
        # alfa_beam is always zero because m_d[1] == Matrix_Bragg[2:3, 1] == 0.
        ky_coeff = (m_d[2] * Matrix_Bragg[2, 2] + m_d[3] * Matrix_Bragg[3, 2]) / 2pi
        kz_coeff = (m_d[2] * Matrix_Bragg[2, 3] + m_d[3] * Matrix_Bragg[3, 3]) / 2pi
        u = b * k0_Bragg_factor * ky_coeff
        v = b * k0_Bragg_factor * kz_coeff
        w = 0.5 * (b * (d_hkl_factor * k0_Bragg_factor + alfa_strain_constant) + Chi_0_Cx * (1 - b))

        hk = k0_Bragg / gam_0 * Thickness / 2
        Cinv = Chi_h_n_Cx * P
        layer_params[i_layers] = LaueLayer{Float64}(u, v, hk, w, q, im * hk * Chi_0_Cx,
                                                    Cinv, q / Cinv)
    end

    # k0_Theta of the last layer is used for the post-processing below
    copy!(buffers.k0_Theta, k0_Theta)
    layers_dev = ArrayT(layer_params)
    K2_dev = ArrayT(K2)
    kx_dev = ArrayT(beam.kx_array)
    ky_dev = ArrayT(beam.ky_array)

    # Process the layers in chunks of layers_per_launch so that we can update
    # the progress bar
    p = Progress(end_layer; enabled=progressbar == true, showspeed=true)
    if progressbar isa Base.RefValue
        progressbar[] = p
    end

    for first_layer in 1:layers_per_launch:end_layer
        last_layer = min(first_layer + layers_per_launch - 1, end_layer)
        layers_kernel!(buffers.R_00_S0, buffers.R_0H_S0,
                       layers_dev, K2_dev, kx_dev, ky_dev,
                       first_layer, last_layer;
                       ndrange=size(buffers.R_00_S0))
        KA.synchronize(backend)
        next!(p; step=last_layer - first_layer + 1)
    end

    ħ = 4.13566733e-15
    ΔE = (Range_E_pos - (-Range_E_neg)) / N_Step      # energy step of the scan (eV)
    Δf = ΔE / ħ;                                      # E = h·f  →  frequency step (Hz)
    T  = 1 / Δf;                                      # total time window covered by the IFFT (s)
    Δt = T / N_Step;                                  # time step per sample (s)
    t_array = Δt * (1:N_Step) * 1e15                  # time (fs)

    diffracted_gaussian_r = nothing
    diffracted_x_profile = nothing
    diffracted_y_profile = nothing
    diffracted_mode_gauss = nothing
    diffracted_phase = nothing
    forward_gaussian_r = nothing
    forward_mode_gauss = nothing
    forward_x_profile = nothing
    forward_y_profile = nothing
    forward_phase = nothing

    for p in plane
        greens_function = p == :diffracted ? buffers.R_0H_S0 : buffers.R_00_S0
        r_s_g_kernel!(buffers.r_s_g,
              greens_function, buffers.Gaussian_kx, buffers.Gaussian_ky,
              buffers.k0_Theta, k0, sigk,
              ndrange=size(buffers.r_s_g))

        fftshift!(buffers.scratch, buffers.r_s_g)
        mul!(buffers.r_s_g, buffers.ifftplan, buffers.scratch)
        gaussian_r = DimArray(fftshift!(buffers.scratch, buffers.r_s_g, (2, 3)),
                              (X(eachindex(beam.kx_array) * beam.um_per_px_x),
                               Y(eachindex(beam.ky_array) * beam.um_per_px_y),
                               Ti(t_array)))

        gaussian_r_2d = squeeze(sum(gaussian_r, dims=3))
        # circshift() to fully shift the signal. The plain fftshift()
        # still leaves a few elements wrapped around the end of the array.
        gaussian_r_2d = circshift(gaussian_r_2d, (0, 20))
        mode_gauss_gpu = abs.(gaussian_r_2d)
        phase_gauss_gpu = angle.(gaussian_r_2d)
        y_profile = squeeze(Array(sum(mode_gauss_gpu, dims=1)))
        x_profile = squeeze(Array(sum(mode_gauss_gpu, dims=2)))

        mode_gauss = permutedims(Array(mode_gauss_gpu), (2, 1))
        phase_gauss = permutedims(Array(phase_gauss_gpu), (2, 1))

        if p == :diffracted
            diffracted_gaussian_r = copy(gaussian_r)
            diffracted_mode_gauss = mode_gauss
            diffracted_x_profile = x_profile
            diffracted_y_profile = y_profile
            diffracted_phase = phase_gauss
        else
            forward_gaussian_r = copy(gaussian_r)
            forward_mode_gauss = mode_gauss
            forward_x_profile = x_profile
            forward_y_profile = y_profile
            forward_phase = phase_gauss
        end
    end

    # fftshift all dimensions, inverse FFT, and then fftshift again over the y
    # and t dimensions.



    # Swap the dimensions of mode_gaus for simpler plotting
    results = (; # R_0H_S0=Array(buffers.R_0H_S0),
               # R_00_S0=Array(buffers.R_00_S0),
               # k0_Theta=Array(buffers.k0_Theta),
               mean_reflectance=mean(buffers.R_0H_S0),
               diffracted_gaussian_r,
               diffracted_mode_gauss,
               diffracted_y_profile,
               diffracted_x_profile,
               diffracted_phase,
               forward_gaussian_r,
               forward_mode_gauss,
               forward_y_profile,
               forward_x_profile,
               forward_phase)

    return results
end

function bragg_strain(
    Energy_Bragg,
    hkl,
    DWF, sf,
    absor,
    Range_E_neg, Range_E_pos,
    Polarization,
    Ang_asy_Deg_strain, pulse,
    n_steps_energy,
    beam,
    crystal_orientation;
    plane::Union{Vector{Symbol}, Symbol}=[:forward, :diffracted],
    # This value should be in radians
    delta_theta_manual=0,
    ArrayT=CuArray,
    max_layers=Inf,
    buffers_ref=default_buffers, progressbar=true)
    # Perpendicular to the surface (100)
    strain_per = pulse.ISD_a

    # Parallel to surface (100)
    strain_par = pulse.ISD_b + pulse.ISD_c

    a_par_strain = sf.a_Par .+ pulse.ISD_a
    b_par_strain = sf.b_Par .+ pulse.ISD_b
    c_par_strain = sf.c_Par .+ pulse.ISD_c

    # Wave Length Bragg
    WaveL_Bragg = h_planck * c_light / Energy_Bragg #m
    k0 = 2 * pi / WaveL_Bragg
    sigk = rho * k0

    layers = length(pulse.thickness_strain) # number of layers

    # Structure factors
    i_F0 = sf.F0
    i_FH = sf.FH
    i_F_H = sf.F_H

    #Asymmetry
    i_Ang_asy_Deg = Ang_asy_Deg_strain

    n_steps_x = length(beam.kx_array)
    n_steps_y = length(beam.ky_array)

    output_shape = (n_steps_x, n_steps_y, n_steps_energy)
    bragg_matrix_shape = (2, 2, n_steps_x, n_steps_y, n_steps_energy)
    if (!isassigned(buffers_ref)
        || !(buffers_ref[] isa BraggSimBuffers)
        || size(buffers_ref[].R_00_S0) != output_shape
        || !(buffers_ref[].M isa ArrayT))
        buffers_ref[] = BraggSimBuffers(output_shape, bragg_matrix_shape; ArrayT)
    end

    buffers = buffers_ref[]

    copy!(buffers.Gaussian_kx, beam.Gaussian_kx)
    copy!(buffers.Gaussian_ky, beam.Gaussian_ky)

    backend = KA.get_backend(buffers.R_00_S0)
    alfa_kernel! = compute_alfa!(backend)
    M_kernel! = compute_M_bragg!(backend)
    r_s_g_kernel! = precompute_r_s_g!(backend)

    end_layer = Int(min(layers, max_layers))
    p = Progress(end_layer; enabled=progressbar == true, showspeed=true)
    if progressbar isa Base.RefValue
        progressbar[] = p
    end

    for i_layers in end_layer:-1:1
        #Crystal parameters
        Thickness = pulse.thickness_strain[i_layers] * 1e-6

        #Expansion of the unit cell
        i_a_Par = a_par_strain[i_layers]
        i_b_Par = b_par_strain[i_layers]
        i_c_Par = c_par_strain[i_layers]

        V = @. i_a_Par * 1e-10 * i_b_Par * 1e-10 * i_c_Par * 1e-10

        d_hkl= 10^-10 / sqrt((hkl.h / i_a_Par)^2 +
            (hkl.k / i_b_Par)^2 +
            (hkl.l / i_c_Par)^2)

        #Trying minimize the effects of exp
        r_e_over_V = 2.8179403267e15 / (i_a_Par*i_b_Par*i_c_Par)

        #Calculation of the permeability
        absor_F0 = absor ? sf.F0 : abs(sf.F0)
        absor_FH = absor ? sf.FH : abs(sf.FH)
        absor_F_H = absor ? sf.F_H : abs(sf.F_H)
        Chi_0_Cx   = r_e_over_V * WaveL_Bragg^2 * absor_F0  / pi
        Chi_h_Cx   = r_e_over_V * WaveL_Bragg^2 * absor_FH  / pi * DWF
        Chi_h_n_Cx = r_e_over_V * WaveL_Bragg^2 * absor_F_H / pi * DWF

        #Beam properties
        k0_Bragg = 2 * pi / WaveL_Bragg

        Theta_Bragg = asin(WaveL_Bragg / (2 * d_hkl)) + delta_theta_manual

        #Definition polarization and Asymmetry
        P = Polarization === :p ? cos(2 * Theta_Bragg) : 1.0

        Ang_asy = Ang_asy_Deg_strain * pi / 180

        # Cosine directers
        gam_0 = cos(-pi/2 + Theta_Bragg + Ang_asy)
        gam_H = cos(pi/2 + Theta_Bragg - Ang_asy)

        b = gam_0 / gam_H

        m_d = ArrayT([0, cos(Ang_asy)/d_hkl, sin(Ang_asy)/d_hkl])

        q = b * Chi_h_Cx * Chi_h_n_Cx * abs(P)^2

        #Range work
        #In case there is assymetry
        Theta_Bragg_Asy = Theta_Bragg + Ang_asy

        WaveL_Bragg_neg = h_planck*c_light / (Energy_Bragg - Range_E_neg) #m
        WaveL_Bragg_pos = h_planck*c_light / (Energy_Bragg + Range_E_pos) #

        Theta_Bragg_neg = asin(WaveL_Bragg_neg / (2*d_hkl)) + Ang_asy
        Theta_Bragg_pos = asin(WaveL_Bragg_pos / (2*d_hkl)) + Ang_asy

        Range_De_neg = Theta_Bragg_neg * 180 / pi #to Deg
        Range_De_pos = Theta_Bragg_pos * 180 / pi #to deg

        Theta_Initial = Range_De_neg
        Steps_De_Theta = (Range_De_pos - Range_De_neg) / n_steps_energy

        if crystal_orientation ##+ diffraction
            Matrix_Bragg = [[1 0                    0]
                            [0 cos(Theta_Bragg_Asy) -sin(Theta_Bragg_Asy)]
                            [0 sin(Theta_Bragg_Asy) cos(Theta_Bragg_Asy)]]
        else  ##- diffraction
            Matrix_Bragg = [[-1 0                    0]
                            [0 -cos(Theta_Bragg_Asy) -sin(Theta_Bragg_Asy)]
                            [0 sin(Theta_Bragg_Asy)  -cos(Theta_Bragg_Asy)]]
        end
        Matrix_Bragg = ArrayT(Matrix_Bragg)

        # Vectorized version of the code
        i_Theta = 1:n_steps_energy

        Theta_De = @. Theta_Initial + (Steps_De_Theta * i_Theta)
        Theta = @. Theta_De * pi / 180 - Ang_asy #Back to rad

        #Calculation of the Energy for each angle
        WaveL = ArrayT(@. 2 * d_hkl * sin(Theta))

        @. buffers.k0_Theta = 2 * pi / WaveL

        # Both perpendicular and parallel strain
        if all(Theta .> Theta_Bragg)
            alfa_strain_constant = (cos(Ang_asy)^2 * tan(Theta_Bragg) + sin(Ang_asy) * cos(Ang_asy)) * strain_per[i_layers] +
                                   (sin(Ang_asy)^2 * tan(Theta_Bragg) - sin(Ang_asy) * cos(Ang_asy)) * strain_par[i_layers]
        else
            alfa_strain_constant = (cos(Ang_asy)^2 * tan(Theta_Bragg) - sin(Ang_asy) * cos(Ang_asy)) * strain_per[i_layers] +
                                   (sin(Ang_asy)^2 * tan(Theta_Bragg) + sin(Ang_asy) * cos(Ang_asy)) * strain_par[i_layers]
        end

        d_hkl_factor = 1 / d_hkl^2
        k0_Bragg_factor = 4pi^2 / k0_Bragg^2
        alfa_kernel!(Matrix_Bragg, beam.kx_array, beam.ky_array, buffers.k0_Theta,
                     m_d, alfa_strain_constant,
                     d_hkl_factor, k0_Bragg_factor,
                     buffers.alfa, ndrange=size(buffers.alfa))

        # Precompute some factors
        Chi_0_factor = Chi_0_Cx * (1 - b)
        Chi_h_n_factor = 1 / (Chi_h_n_Cx * P)
        k0_Bragg_gam_factor = k0_Bragg / gam_0
        M_kernel!(i_layers, end_layer,
                  b, buffers.alfa, Chi_0_Cx, q, Thickness,
                  Chi_0_factor, Chi_h_n_factor, k0_Bragg_gam_factor,
                  buffers.M, buffers.log_det_M,
                  ndrange=size(buffers.alfa))
        KA.synchronize(backend)
        next!(p)
    end

    @. buffers.R_0H_S0 = -buffers.M[2, 1, :, :, :] / buffers.M[2, 2, :, :, :]
    # The forward amplitude is M11 + M12 * R_0H = (M11 * M22 - M12 * M21) / M22 =
    # det(M) / M22. Computing it from the matrix elements directly is numerically
    # unstable: inside the Darwin band one wavefield grows exponentially through
    # thick layers, so M11 * M22 and M12 * M21 are huge and nearly cancel, and the
    # result ends up depending on how the crystal is split into layers. Instead
    # we use the analytic determinant, the product of the layer determinants,
    # which is accumulated by compute_M_bragg!(). M is rescaled per layer in
    # compute_M_bragg!() to avoid overflow, and log_det_M accounts for that so
    # that the scale factors cancel in the ratio.
    @. buffers.R_00_S0 = exp(buffers.log_det_M) / buffers.M[2, 2, :, :, :]

    diffracted_x_profile = nothing
    diffracted_y_profile = nothing
    diffracted_mode_gauss = nothing
    diffracted_phase = nothing
    forward_mode_gauss = nothing
    forward_x_profile = nothing
    forward_y_profile = nothing
    forward_phase = nothing
    for p in plane
        greens_function = p == :diffracted ? buffers.R_0H_S0 : buffers.R_00_S0
        r_s_g_kernel!(buffers.r_s_g,
                      greens_function, buffers.Gaussian_kx, buffers.Gaussian_ky,
                      buffers.k0_Theta, k0, sigk,
                      ndrange=size(buffers.r_s_g))

        fftshift!(buffers.scratch, buffers.r_s_g)
        mul!(buffers.r_s_g, buffers.ifftplan, buffers.scratch)
        gaussian_r = fftshift!(buffers.scratch, buffers.r_s_g, (2, 3))

        gaussian_r_2d = squeeze(sum(gaussian_r, dims=3))
        # circshift() to fully shift the signal. The plain fftshift()
        # still leaves a few elements wrapped around the end of the array.
        gaussian_r_2d = circshift(gaussian_r_2d, (0, 20))
        mode_gauss_gpu = abs.(gaussian_r_2d)
        phase_gauss_gpu = angle.(gaussian_r_2d)
        y_profile = squeeze(Array(sum(mode_gauss_gpu, dims=1)))
        x_profile = squeeze(Array(sum(mode_gauss_gpu, dims=2)))

        mode_gauss = permutedims(Array(mode_gauss_gpu), (2, 1))
        phase_gauss = permutedims(Array(phase_gauss_gpu), (2, 1))

        if p == :diffracted
            diffracted_mode_gauss = mode_gauss
            diffracted_x_profile = x_profile
            diffracted_y_profile = y_profile
            diffracted_phase = phase_gauss
        else
            forward_mode_gauss = mode_gauss
            forward_x_profile = x_profile
            forward_y_profile = y_profile
            forward_phase = phase_gauss
        end
    end

    # Swap the dimensions of mode_gaus for simpler plotting
    results = (; # R_0H_S0=Array(buffers.R_0H_S0),
               # R_00_S0=Array(buffers.R_00_S0),
               # k0_Theta=Array(buffers.k0_Theta),
               mean_reflectance=mean(buffers.R_0H_S0),
               diffracted_mode_gauss,
               diffracted_y_profile,
               diffracted_x_profile,
               diffracted_phase,
               forward_mode_gauss,
               forward_y_profile,
               forward_x_profile,
               forward_phase)

    return results
end

"""
Slow but simple reference implementation of the simulation.
"""
function laue_strain_reference(
    a_Par_strain, b_Par_strain, c_Par_strain,
    Energy_Bragg,
    Energy_center_strain, hkl,
    DWF, sf,
    absor,
    Range_E_neg, Range_E_pos,
    Polarization,
    Ang_asy_Deg_strain, pulse,
    N_Step,
    ky_array, kx_array,
    crystal_orientation,
    strain_per,strain_par)
    # Constants
    c_light= 299792458                   #Light Speed m/s
    h_planck = 4.13566733*10^-15         #eV

    #h_plank and c_light
    hc = 1.2398e-06;

    r_e = 2.8179403267*10^-15

    # Calculations
    #Wave Length Bragg
    WaveL_Bragg = h_planck * c_light / Energy_Bragg #m

    layers = length(pulse.thickness_strain) # number of layers

    #print(layers)
    #time_past = 0;

    #Miller index of the reflection
    i_h_Miller = hkl[1]
    i_k_Miller = hkl[2]
    i_l_Miller = hkl[3]

    #Structure factors
    i_F0 = sf.F0
    i_FH = sf.FH
    i_F_H = sf.F_H

    #Central energy of the beam
    i_Energy_center = Energy_center_strain

    #Asymmetry
    i_Ang_asy_Deg = Ang_asy_Deg_strain

    #Loop all layers
    R_00_S0 = nothing
    R_0H_S0 = nothing
    local k0_Theta
    for i_layers in 1:layers
        tic = time()
        @info "Computing layer $(i_layers)..."
        #Crystal parameters
        Thickness = pulse.thickness_strain[i_layers] * 1e-6

        #Expansion of the unit cell
        i_a_Par = a_Par_strain[i_layers]
        i_b_Par = b_Par_strain[i_layers]
        i_c_Par = c_Par_strain[i_layers]

        #Calculation of the matrix
        V = i_a_Par*10^-10 * i_b_Par*10^-10 * i_c_Par*10^-10;

        d_hkl= 10^-10 / sqrt((i_h_Miller/(i_a_Par))^2 + (i_k_Miller/(i_b_Par))^2 + (i_l_Miller/(i_c_Par))^2)

        #Trying minimize the effects of exp
        r_e_over_V = 2.8179403267*10^15 / (i_a_Par*i_b_Par*i_c_Par)

        #Calculation of the permeability
        if !absor
            Chi_0_Cx   = r_e_over_V * WaveL_Bragg^2 * abs(sf.F0) /  pi
            Chi_h_Cx   = r_e_over_V * WaveL_Bragg^2 * abs(sf.FH) /  pi * DWF
            Chi_h_n_Cx = r_e_over_V * WaveL_Bragg^2 * abs(sf.F_H) / pi * DWF
        else
            Chi_0_Cx   = r_e_over_V * WaveL_Bragg^2 * sf.F0 /  pi
            Chi_h_Cx   = r_e_over_V * WaveL_Bragg^2 * sf.FH /  pi * DWF
            Chi_h_n_Cx = r_e_over_V * WaveL_Bragg^2 * sf.F_H / pi * DWF
        end

        #Beam properties
        k0_Bragg = 2 * pi / WaveL_Bragg

        Theta_Bragg = asin(WaveL_Bragg / (2 * d_hkl))

        #Definition polarization and Asymmetry
        if Polarization === :p
            P = cos(2 * Theta_Bragg)
        else
            P = 1
        end

        Ang_asy = Ang_asy_Deg_strain * pi / 180

        #Cosine directers
        gam_0 = sin(pi/2 - Theta_Bragg + Ang_asy)
        gam_H = sin(pi/2 + Theta_Bragg - Ang_asy)

        b = gam_0 / gam_H

        m_d = [0, cos(Ang_asy)/d_hkl, sin(Ang_asy)/d_hkl]

        q = b * Chi_h_Cx * Chi_h_n_Cx * abs(P)^2

        #Range work
        #In case there is assymetry
        Theta_Bragg_Asy = Theta_Bragg + Ang_asy

        WaveL_Bragg_neg = h_planck*c_light / (Energy_Bragg - Range_E_neg) #m
        WaveL_Bragg_pos = h_planck*c_light / (Energy_Bragg + Range_E_pos) #

        Theta_Bragg_neg = asin(WaveL_Bragg_neg / (2*d_hkl)) + Ang_asy
        Theta_Bragg_pos = asin(WaveL_Bragg_pos / (2*d_hkl)) + Ang_asy

        Range_De_neg = Theta_Bragg_neg * 180 / pi #to Deg
        Range_De_pos = Theta_Bragg_pos * 180 / pi #to deg

        Theta_Initial = Range_De_neg
        Steps_De_Theta = (Range_De_pos - Range_De_neg) / N_Step

        if crystal_orientation ##+ diffraction
            Matrix_Bragg = [[1 0                    0]
                            [0 cos(Theta_Bragg_Asy) -sin(Theta_Bragg_Asy)]
                            [0 sin(Theta_Bragg_Asy) cos(Theta_Bragg_Asy)]]
        else  ##- diffraction
            Matrix_Bragg = [[-1 0                    0]
                            [0 -cos(Theta_Bragg_Asy) -sin(Theta_Bragg_Asy)]
                            [0 sin(Theta_Bragg_Asy)  -cos(Theta_Bragg_Asy)]]
        end

        # Vectorized version of the code
        i_Theta = 1:N_Step

        Theta_De = @. Theta_Initial + (Steps_De_Theta * i_Theta) #i think i do a vector
        Theta = @. Theta_De * pi / 180 - Ang_asy #Back to rad

        #Calculation of the Energy for each angle
        WaveL = @. 2 * d_hkl * sin(Theta)

        Energy = @. hc / WaveL #hc is a constatant to transfor energy en wavelength

        #We save the value of the diference of the energy in an array
        E_Scan =  @. Energy - Energy_Bragg

        k0_Theta = @. 2 * pi / WaveL

        #########################
        ##CODE###
        #################################################################################################
        kx_arrayr = reshape(kx_array, (length(kx_array), 1, 1))
        ky_arrayr = reshape(ky_array, (1, length(ky_array), 1))
        k0_Thetar = reshape(k0_Theta, (1, 1, length(k0_Theta)))

        kz0 = @. sqrt(k0_Thetar^2 - ky_arrayr^2 - kx_arrayr^2)

        k0_x = @views Matrix_Bragg[:, 1][:, newaxis, newaxis, newaxis] .* kx_arrayr[newaxis, :, :, :]
        k0_y = @views Matrix_Bragg[:, 2][:, newaxis, newaxis, newaxis] .* ky_arrayr[newaxis, :, :, :]
        k0_z = @views Matrix_Bragg[:, 3][:, newaxis, newaxis, newaxis] .* kz0[newaxis, :, :, :]
        k0_beam = @. k0_x + k0_y + k0_z

        alfa_beam = (m_d[1] * k0_beam[1, :, :, :] +
            m_d[2] * k0_beam[2, :, :, :] +
            m_d[3] * k0_beam[3, :, :, :]) / 2 / pi

        if all(Theta .> Theta_Bragg)
            # Both perpendicular and parallel strain
            alfa = @. ((2alfa_beam + 1 / d_hkl^2) * 4pi^2 / k0_Bragg^2 +
                (sin(Ang_asy)^2 * tan(Theta_Bragg) - sin(Ang_asy) * cos(Ang_asy)) * strain_per[i_layers] +
                (cos(Ang_asy)^2 * tan(Theta_Bragg) - sin(Ang_asy) * cos(Ang_asy)) * strain_par[i_layers])
        else
            # Both perpendicular and parallel strain
            alfa = @. ((2alfa_beam + 1 / d_hkl^2) * 4pi^2 / k0_Bragg^2 +
                (sin(Ang_asy)^2 * tan(Theta_Bragg) + sin(Ang_asy) * cos(Ang_asy)) * strain_per[i_layers] +
                (cos(Ang_asy)^2 * tan(Theta_Bragg) + sin(Ang_asy) * cos(Ang_asy)) * strain_par[i_layers])
        end

        # Definition of y
        y = @. 0.5 * (b * alfa + Chi_0_Cx * (1 - b))
        q_y_sqrt = @. sqrt(q + y^2)

        R2 = @. (-y + q_y_sqrt) / (Chi_h_n_Cx * P)
        R1 = @. (-y - q_y_sqrt) / (Chi_h_n_Cx * P)
        R_diff = R2 - R1

        X_1 = @. 0.5 * (Chi_0_Cx + (-y + q_y_sqrt))
        X_2 = @. 0.5 * (Chi_0_Cx + (-y - q_y_sqrt))

        expX1 = @. exp(1im * k0_Bragg / gam_0 * X_1 * Thickness)
        expX2 = @. exp(1im * k0_Bragg / gam_0 * X_2 * Thickness)

        if i_layers == 1
            # First layer
            R_00_S0 = @. (R2 * expX1 - R1 * expX2) / R_diff
            R_0H_S0 = @. R2 * R1 * (expX1 - expX2) / R_diff
        else
            # Next layers
            R_00_S = @. (((R2 * expX1 - R1 * expX2)  / R_diff) * R_00_S0 +
                ((expX2 - expX1)            / R_diff) * R_0H_S0)
            R_0H_S = @. ((R2 * R1 * (expX1 - expX2)  / R_diff) * R_00_S0 +
                ((R2 * expX2 - R1 * expX1)  / R_diff) * R_0H_S0)
            R_00_S0 = R_00_S
            R_0H_S0 = R_0H_S
        end
    end

    return R_0H_S0, R_00_S0, k0_Theta
end
