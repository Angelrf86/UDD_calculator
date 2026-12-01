function read_element(energy_center, energies=Sif1f2)
    for i in 1:size(energies)[1]
        if energies[max(1, i - 1), 1] < energy_center <= energies[i, 1]
            return energies[i, 2], energies[i, 3]
        end
    end

    error("No energy found")
end

function structure_factor(hkl, energy_center; element = :Si,
                             a_Par=5.431, b_Par=5.431, c_Par=5.431)
    #To calculate f1 and f2 without table:
    #http://lampx.tugraz.at/~hadley/ss1/crystaldiffraction/atomicformfactors/formfactors.php
    if element == :C

        Z = 6

        #Cell parameters
        a_Par = 3.567
        b_Par = 3.567
        c_Par = 3.567
        #Cell angles
        α_par = 90
        β_par = 90
        γ_par = 90

        #cell_structure = 'dia' #Diamond cell strucuture

        #Reflections and atomic structure factor
        f_0 = if hkl in ((4,0,0), (0,4,0), (0,0,4))
            1.6077047
        elseif hkl in ((1,1,1))
            3.1379116
        elseif hkl in ((2,2,0), (2,0,2), (0,2,2))
            2.029862
        elseif hkl in ((3,1,1), (1,3,1), (1,1,3))
            1.7972306
        elseif hkl in ((3,1,3), (3,3,1), (1,3,3))
            1.5400894
        elseif hkl in ((5,1,1), (1,5,1), (1,1,5))
            1.4097152
        elseif hkl in ((2,2,4), (4,2,2), (2,4,2))
            1.454006
        elseif hkl in ((4,4,4))
            1.1557
        elseif hkl in ((5,3,3), (3,5,3), (3,3,5))
            1.20988
        elseif hkl in ((5,1,3), (5,3,1), (3,5,1),(3,1,5),(1,5,3),(1,3,5))
            1.3040249

        elseif hkl in ((4,4,0), (4,0,4),(0,4,4))
            1.3420491
        elseif hkl in ((5,1,5),(1,5,5),(5,5,1))
            1.1248178
        elseif hkl in (3,3,3)
            1.4097152
        else
            error("Unsupported Miller indices: $(hkl)")
        end

        # Imaginary and real part of the structure factor from table https://henke.lbl.gov/optical_constants/asf.html
        # num = xlsread('Diamond_f1_f2.xlsx');
        #num = xlsread('elements/Cf1f2.xlsx'); #Matlab
        f_1, f_2 = read_element(energy_center, Cf1f2)
        h, k, l = hkl
        print(h)

        coef = (1 + (-1)^(h + k) + (-1)^(h + l) + (-1)^(k + l)) * (1 + (-1im)^(h + k + l))

        F0 = (Z + f_1 + 1im * f_2) * 8
        FH = (f_0 + f_1 + 1im * f_2) * abs(coef)
        F_H = (f_0 + f_1 + 1im * f_2) * abs(coef)

    elseif element == :Au

        Z = 79
        
        a_Par = 4.065 
        b_Par = 4.065 
        c_Par = 4.065
        
        α_par = 90
        β_par = 90
        γ_par = 90
        
        
        #cell_structure = 'fcc'; %crystalline structure
        
        h, k, l = hkl
        
        d = 1/sqrt(h^2/a_Par^2+k^2/b_Par^2+l^2/c_Par^2) #d-spacing
        
        q = 4 * pi/ (2*d) # q vector
        
        a_atom_fact = [16.8819,18.5913,25.5582,5.86]
        b_atom_fact = [0.4511,8.6216,1.4826,36.3956]
        c = 12.0658
        
        f_0 = 0
        for (i_atom_fact) in LinRange(1, 4, 4)
            ii_atom =  Int(i_atom_fact)
            f_0 = f_0 + a_atom_fact[ii_atom]*exp(-b_atom_fact[ii_atom]*(q/(4*pi))^2)
        end
        f_0 = f_0 + c

       
        #Imaginary and real part of the structure factor from table https://henke.lbl.gov/optical_constants/asf.html
        f_1, f_2 = read_element(energy_center, Auf1f2)
        
    
       coef = (1 + (-1)^(h+k) + (-1)^(h+l) + (-1)^(k+l))
        F0 = (Z + f_1 + 1im * f_2) * 4
        FH = (f_0 + f_1 + 1im * f_2) * abs(coef)
        F_H = (f_0 + f_1 + 1im * f_2) * abs(coef) 

    elseif element == :Si
        Z = 14

        a_Par=5.431
        b_Par=5.431
        c_Par=5.431

        α_par = 90
        β_par = 90
        γ_par = 90

        f_0 = if hkl in ((5, 1, 3), (5,3,1), (3,5,1), (3,1,5), (1,5,3), (1,3,5))
            5.92227
        elseif hkl in ((3,1,1), (1,3,1), (1,1,3))
            8.2626997
        elseif hkl == (1,1,1)
            10.702846
        elseif hkl == (2,2,2)
            8.020314083307321
        elseif hkl in ((2,2,0), (2,0,2), (0,2,2))
            8.8399534
        elseif hkl in ((4,0,0), (0,4,0), (0,0,4))
            7.5887902
        elseif hkl in ((3,3,1), (1,3,3), (3,1,3))
            7.2654482
        elseif hkl in ((4,4,0), (0,4,4), (4,0,4))
            6.143148
        elseif hkl == (3,3,3)
            6.5355327
        elseif hkl == (5,5,5)
            3.8871919
        elseif hkl in ((1,5,5), (5,1,5), (5,5,1))
            4.9354269
        elseif hkl in ((5,5,3), (5,3,5), (3,5,5))
            4.5371446
        elseif hkl in ((3,3,5), (3,5,3), (5,3,3))
            5.3936593
        elseif hkl in ((8,0,0), (0,8,0), (0,0,8))
            4.3147635
        elseif hkl in ((0,4,8), (4,0,8), (8,4,8), (8,4,0), (4,8,0), (0,8,4))
            3.585777
        else
            error("Unsupported Miller indices: $(hkl)")
        end

        f_1, f_2 = read_element(energy_center, Sif1f2)
        h, k, l = hkl

        coef = (1 + (-1)^(h + k) + (-1)^(h + l) + (-1)^(k + l)) * (1 + (-1im)^(h + k + l))
        F0 = (Z + f_1 + 1im * f_2) * 8
        FH = (f_0 + f_1 + 1im * f_2) * abs(coef)
        F_H = (f_0 + f_1 + 1im * f_2) * abs(coef)

    elseif element == :Ge

        Z = 32

        a_Par = 5.658
        b_Par = 5.658
        c_Par = 5.658

        α_par = 90
        β_par = 90
        γ_par = 90

        f_0 = if hkl in ((5,1,3), (5,3,1), (3,5,1),(3,1,5),(1,5,3),(1,3,5))
            15.622178200533803
        elseif hkl in ((3,1,1),(1,3,1),(1,1,3))
            22.378056270949067
        elseif hkl in ((1,1,1))
            27.367058878665116
        elseif hkl in ((2,2,0),(2,0,2),(0,2,2))
            23.797789346546946
        elseif hkl in ((4,0,0), (0,4,0), (0,0,4))
            20.461697153045826
        elseif hkl in ((3,3,1), (1,3,3), (3,1,3))
            19.486433565396258
        elseif hkl in ((4,4,0), (0,4,4), (4,0,4))
            16.21692019691965
        elseif hkl in ((3,3,3))
            17.324324213026493
        elseif hkl in ((5,5,5))
            10.665062488265056
        elseif hkl in ((1,5,5), (5,1,5), (5,5,1))
            13.103721306960553
        elseif hkl in ((5,5,3), (5,3,5), (3,5,5))
            12.150938489418056
        elseif hkl in ((3,3,5), (3,5,3), (5,3,3))
            14.242875380623753
        elseif hkl in ((8,0,0), (0,8,0), (0,0,8))
            11.63309041116516
        elseif hkl in ((4,4,4))
            13.506653614349618
        else
            error("Unsupported Miller indices: $(hkl)")
        end

        f_1, f_2 = read_element(energy_center, Gef1f2)
        h, k, l = hkl

        coef = (1 + (-1)^(h + k) + (-1)^(h + l) + (-1)^(k + l)) * (1 + (-1im)^(h + k + l))
        F0 = (Z + f_1 + 1im * f_2) * 8
        FH = (f_0 + f_1 + 1im * f_2) * abs(coef)
        F_H = (f_0 + f_1 + 1im * f_2) * abs(coef)
    elseif element == :W
        Z = 74

        a_Par = 3.155
        b_Par = 3.155
        c_Par = 3.155

        α_par = 90
        β_par = 90
        γ_par = 90

        cell_structure = :bcc

        h, k, l = hkl

        d = 1/sqrt(h^2/a_Par^2+k^2/b_Par^2+l^2/c_Par^2) #d-spacing

        q = 4 * pi/ (2*d) # q vector

        #auto calculation of the atomic form factor using http://lampx.tugraz.at/~hadley/ss1/crystaldiffraction/atomicformfactors/formfactors.php
        a_atom_fact = [29.0818,15.43,14.4327,5.11982]
        b_atom_fact = [1.72029,9.2259,0.321703,57.056]
        c = 9.8875

        f_0 = 0
        for (i_atom_fact) in LinRange(1, 4, 4)
            ii_atom =  Int(i_atom_fact)
            f_0 = f_0 + a_atom_fact[ii_atom]*exp(-b_atom_fact[ii_atom]*(q/(4*pi))^2)
        end
        f_0 = f_0 + c

        #Imaginary and real part of the structure factor from table https://henke.lbl.gov/optical_constants/asf.html

        f_1, f_2 = read_element(energy_center, Wf1f2)


        coef = (1 + (-1)^(h+k+l))
        F0 = (Z + f_1 + 1im * f_2) * 2
        FH = (f_0 + f_1 + 1im * f_2) * abs(coef)
        F_H = (f_0 + f_1 + 1im * f_2) * abs(coef)
    end

    return (; Z, F0, FH, F_H, a_Par, b_Par, c_Par, α_par, β_par, γ_par)

    ##### Type of structures:
    #if cell_structure == :dia #Diamond

    #    coef = (1 + (-1)^(h_Miller+k_Miller) + (-1)^(h_Miller+l_Miller) + (-1)^(k_Miller+l_Miller)) * (1 + (-1i)^(h_Miller+k_Miller+l_Miller))
    #    F0 = (Z + f_1 + 1i * f_2) * 8
    #    FH = (f_0 + f_1 + 1i * f_2) * abs(coef)
    #    F_H = (f_0 + f_1 + 1i * f_2) * abs(coef)

    #elseif cell_structure == :fcc #Face center cubic

    #    coef = (1 + (-1)^(h_Miller+k_Miller) + (-1)^(h_Miller+l_Miller) + (-1)^(k_Miller+l_Miller))
    #    F0 = (Z + f_1 + 1i * f_2) * 4
    #    FH = (f_0 + f_1 + 1i * f_2) * abs(coef)
    #    F_H = (f_0 + f_1 + 1i * f_2) * abs(coef)

    #elseif cell_structure == :bcc #Body center cubic

    #    coef = (1 + (-1)^(h_Miller+k_Miller+l_Miller))
    #    F0 = (Z + f_1 + 1i * f_2) * 2
    #    FH = (f_0 + f_1 + 1i * f_2) * abs(coef)
    #    F_H = (f_0 + f_1 + 1i * f_2) * abs(coef)

    #end
end


"""
Definition of the incoming x-ray beam profile

"""
function compute_beam(fwhm_x=0.5e-6, fwhm_y=0.5e-6; steps_x=40, steps_y=1000, I_range_x = 1, I_range_y = 500, yshift=0)
    # Definition of the two Gaussians for x and y of the incomming beam


    x0_array = 0
    y0_array = 0

    um_per_px_y = I_range_y / steps_y
    um_per_px_x = I_range_x / steps_x

    x_array = range(-I_range_x/2, I_range_x/2, steps_x) .* 10^-6
    y_array = range(-I_range_y/2, I_range_y/2, steps_y) .* 10^-6
    y_array = circshift(y_array, yshift)
    sigma_x = fwhm_x / 2.355
    sigma_y = fwhm_y / 2.355

    Gaussian_x = @. exp(-((x_array - x0_array)/sigma_x)^2 / 2)
    Gaussian_y = @. exp(-((y_array - y0_array)/sigma_y)^2 / 2)

    # Calculation of the ky_array and the kx_array vectors
    dx = x_array[2] - x_array[1]
    dy = y_array[2] - y_array[1]

    dkx = 2*pi/(steps_x * dx)
    dky = 2*pi/(steps_y * dy)

    kx_array = dkx * range(-steps_x/2, steps_x/2, steps_x)
    ky_array = dky * range(-steps_y/2, steps_y/2, steps_y)

    Gaussian_kx = FFTW.fftshift(FFTW.fft(Gaussian_x))
    Gaussian_ky = FFTW.fftshift(FFTW.fft(Gaussian_y))

    return (; x_array, y_array,
            Gaussian_x, Gaussian_y,
            kx_array, ky_array,
            Gaussian_kx, Gaussian_ky,
            um_per_px_x, um_per_px_y)
end



"""
Definition of the strain profile.

- Thickness in micrometers um
- Step_layer is given in angstrom
- Step of the strain net in angstrom
"""
function Bipolar_with_surface_exp(thickness; n_layers=3, #step_layer=100_000_0,
        Strain_Val_a = 0.0, Strain_Val_b = 0.000, Strain_Val_c = 0.000,
        Interfase_Val_a = 10_000_0, Interfase_Val_b = 10_000_0, Interfase_Val_c = 10_000_0,
        cdepth_a = 500, cdepth_b = 500, cdepth_c = 500, Compressed_strain1 = false,
        Strain_Val_a2 = 0.0, Strain_Val_b2 = 0.0, Strain_Val_c2 = 0.0,
        Interfase_Val_a2 = 10_000_0, Interfase_Val_b2 = 10_000_0, Interfase_Val_c2 = 10_000_0,
        cdepth_a2 = 500, cdepth_b2 = 500, cdepth_c2 = 500, Compressed_strain2 = false)
    
    thickness_layer = thickness * 10^4  # Thickness to Angstrom
    step_layer = thickness_layer / n_layers

 
    n_steps_layers = round(Int, thickness_layer / step_layer) #Calculation of the number of layers

    # generation of the net
    x_ISD = if n_steps_layers == 1
        [thickness_layer]
    else
        range(1, thickness_layer, n_steps_layers)
    end


    #Front Surface
    R_coefficient_exp_a = 1/(10*Interfase_Val_a)
    R_coefficient_exp_b = 1/(10*Interfase_Val_b)
    R_coefficient_exp_c = 1/(10*Interfase_Val_c)

    #Rear surface
    R_coefficient_exp_a2 = 1/(10*Interfase_Val_a2)
    R_coefficient_exp_b2 = 1/(10*Interfase_Val_b2)
    R_coefficient_exp_c2 = 1/(10*Interfase_Val_c2)


#    else: #expansive strain
    ISD_a = @. 2 * Strain_Val_a * exp(-R_coefficient_exp_a * x_ISD)
    ISD_b = @. 2 * Strain_Val_b * exp(-R_coefficient_exp_b * x_ISD)
    ISD_c = @. 2 * Strain_Val_c * exp(-R_coefficient_exp_c * x_ISD)

    #Bipolar waves
    #First wave
    R_coefficient_a = Interfase_Val_a/2
    R_coefficient_b = Interfase_Val_b/2
    R_coefficient_c = Interfase_Val_c/2

    #second wave
    R_coefficient_a2 = Interfase_Val_a2/2
    R_coefficient_b2 = Interfase_Val_b2/2
    R_coefficient_c2 = Interfase_Val_c2/2

    # Bipolar wave:
    if Compressed_strain1 #compressed
        ISD_a = @. ISD_a - Strain_Val_a * exp(- (x_ISD - cdepth_a + Interfase_Val_a/2)^2 / (2 * R_coefficient_a^2))
        ISD_a = @. ISD_a + Strain_Val_a * exp(- (x_ISD - cdepth_a - Interfase_Val_a/2)^2 / (2 * R_coefficient_a^2))
        ISD_b = @. ISD_b - Strain_Val_b * exp(- (x_ISD - cdepth_b + Interfase_Val_b/2)^2 / (2 * R_coefficient_b^2))
        ISD_b = @. ISD_b + Strain_Val_b * exp(- (x_ISD - cdepth_b - Interfase_Val_b/2)^2 / (2 * R_coefficient_b^2))
        ISD_c = @. ISD_c - Strain_Val_c * exp(- (x_ISD - cdepth_c + Interfase_Val_c/2)^2 / (2 * R_coefficient_c^2))
        ISD_c = @. ISD_c + Strain_Val_c * exp(- (x_ISD - cdepth_c - Interfase_Val_c/2)^2 / (2 * R_coefficient_c^2))
    else #expansive strain
        ISD_a = @. ISD_a + Strain_Val_a * exp(- (x_ISD - cdepth_a + Interfase_Val_a/2)^2 / (2 * R_coefficient_a^2))
        ISD_a = @. ISD_a - Strain_Val_a * exp(- (x_ISD - cdepth_a - Interfase_Val_a/2)^2 / (2 * R_coefficient_a^2))
        ISD_b = @. ISD_b + Strain_Val_b * exp(- (x_ISD - cdepth_b + Interfase_Val_b/2)^2 / (2 * R_coefficient_b^2))
        ISD_b = @. ISD_b - Strain_Val_b * exp(- (x_ISD - cdepth_b - Interfase_Val_b/2)^2 / (2 * R_coefficient_b^2))
        ISD_c = @. ISD_c + Strain_Val_c * exp(- (x_ISD - cdepth_c + Interfase_Val_c/2)^2 / (2 * R_coefficient_c^2))
        ISD_c = @. ISD_c - Strain_Val_c * exp(- (x_ISD - cdepth_c - Interfase_Val_c/2)^2 / (2 * R_coefficient_c^2))
    end

    #second wave
    if Compressed_strain2 #compressed
        ISD_a = @. ISD_a - Strain_Val_a2 * exp(- (x_ISD - cdepth_a2 + Interfase_Val_a2/2)^2 / (2 * R_coefficient_a2^2))
        ISD_b = @. ISD_b - Strain_Val_b2 * exp(- (x_ISD - cdepth_b2 + Interfase_Val_b2/2)^2 / (2 * R_coefficient_b2^2))
        ISD_c = @. ISD_c - Strain_Val_c2 * exp(- (x_ISD - cdepth_c2 + Interfase_Val_c2/2)^2 / (2 * R_coefficient_c2^2))
        ISD_a = @. ISD_a + Strain_Val_a2 * exp(- (x_ISD - cdepth_a2 - Interfase_Val_a2/2)^2 / (2 * R_coefficient_a2^2))
        ISD_b = @. ISD_b + Strain_Val_b2 * exp(- (x_ISD - cdepth_b2 - Interfase_Val_b2/2)^2 / (2 * R_coefficient_b2^2))
        ISD_c = @. ISD_c + Strain_Val_c2 * exp(- (x_ISD - cdepth_c2 - Interfase_Val_c2/2)^2 / (2 * R_coefficient_c2^2))
    else #expansive strain
        ISD_a = @. ISD_a + Strain_Val_a2 * exp(- (x_ISD - cdepth_a2 + Interfase_Val_a2/2)^2 / (2 * R_coefficient_a2^2))
        ISD_b = @. ISD_b + Strain_Val_b2 * exp(- (x_ISD - cdepth_b2 + Interfase_Val_b2/2)^2 / (2 * R_coefficient_b2^2))
        ISD_c = @. ISD_c + Strain_Val_c2 * exp(- (x_ISD - cdepth_c2 + Interfase_Val_c2/2)^2 / (2 * R_coefficient_c2^2))
        ISD_a = @. ISD_a - Strain_Val_a2 * exp(- (x_ISD - cdepth_a2 - Interfase_Val_a2/2)^2 / (2 * R_coefficient_a2^2))
        ISD_b = @. ISD_b - Strain_Val_b2 * exp(- (x_ISD - cdepth_b2 - Interfase_Val_b2/2)^2 / (2 * R_coefficient_b2^2))
        ISD_c = @. ISD_c - Strain_Val_c2 * exp(- (x_ISD - cdepth_c2 - Interfase_Val_c2/2)^2 / (2 * R_coefficient_c2^2))
    end

    ISD_steps = step_layer * ones(n_steps_layers)
    ISD_steps *= 1e-4

    return (; x_ISD, ISD_a, ISD_b, ISD_c, thickness_strain=ISD_steps)
end

"""
Function to calculate the strain profile following the Thomsen paper: PRB 34 6 1986
Following Lings JPCM 18 2006 9231

Variables:
element = 'Ge';
Thickness_Crystal_um = 300; %um 300um
Thickness_Crystal_nostrain_um = 250; %um 200um of no strain
step_in_depth_um = 0.1;%um 100 nm
Q_l = 4e-3; % J/cm2 4 mJ/cm2 Energy laser
abs_depth_l_nm = 200;% 200nm for Ge with 800nm
laser_wl = 800; %Laser wavelenght in nm
Factor_tanh =1e9, %It is a factor that it is use for the tanh approximation
R_l = 33 %reflectivity for Si

Time variables:
time_step_ps = 8000;  %time is in ps after laser hit
"""
function Thomsen_model(; thickness=300, Thickness_Crystal_strain_um=50,
                       step_in_depth_um=0.1, laser_wl=800, Q_l=4e-3, R_l=33,
                       abs_depth_l_nm=200, Factor_tanh=1e9, time_step_ps=800,
                       v_sl=8433, v_st=5800, factor_lt=1,Anisotropic = false,
                       orthogonal_strain_zero = false, bipolar_trans = false, compressive = true)
    # From um to m
    Thickness_Crystal_um = thickness * 1e-6
    Thickness_Crystal_strain = Thickness_Crystal_strain_um * 1e-6
    Thickness_Crystal_nostrain = Thickness_Crystal_um - Thickness_Crystal_strain
    step_in_depth = step_in_depth_um * 1e-6

    # Depth crystal
    steps_depth = Thickness_Crystal_strain / step_in_depth
    n_steps = round(Int, steps_depth) + 1
    z = collect(range(step_in_depth, Thickness_Crystal_strain, n_steps))

    # Thickness_Crystal_strain_um
    thickness_strain = step_in_depth * ones(n_steps)

    # Laser parameters conversion
    hc = 1239.8
    E_p = hc / laser_wl     #E_p = 1.5497;%for 800nm
    ADL = abs_depth_l_nm * 1e-9 #Absoption depth to cm from nm

    # Time to s
    t_step = time_step_ps * 1e-12

    # Si
    C₁ = 1.66 #J/K/cm3 Si
    # vₛ = 8433 # m/s Speed sound Si m/s longitudinal
    #v_s = 5800 # m/s Speed sound Si m/s transversal

    #Anisotrpy
    C11 = 16.6e11 #dm/cm2
    C12 = 6.4e11 #dm/cm2
    # Lings
    ϕβ = 4.08e-5 #K-1 Si %relates to the  linear expansion coeficient
    E_g  = 1.12 #eV Si

    # Thomsen
    Cₘ = 700 #J/kg/K Si
    ρ =  2.33 #g/cm3 Si
    Cᵥ = Cₘ * 1e-3 * ρ #J/K/cm3 Specific heat per unit volume
    β = 7.5e-6 #K-1  the  linear expansion coeficient Si
    η =  0.27 #Poisson ratio Si International System

    strain_f = @. Q_l * ϕβ * (E_p - E_g) / (100 * ADL * C₁ * E_p) #strain pre factor
    # Perpendicular
    strainTH_per = @. strain_f * (exp(-z / ADL) - 0.5 * (exp(-(z + v_sl * t_step)/ADL) + exp(-abs(z - v_sl * t_step) / ADL) * tanh((z - v_sl * t_step) * Factor_tanh)))

    # Parallel
    if !Anisotropic
        #Expansive
        if !bipolar_trans
            if compressive
                strainTH_par = @. factor_lt * strain_f * (exp(-z / ADL) - 0.5 * (exp(-(z + v_st * t_step)/ADL) + exp(-abs(z - v_st * t_step) / ADL)))
            else #expansive
                strainTH_par = @. factor_lt * strain_f * (exp(-z / ADL) - 0.5 * (exp(-(z + v_st * t_step)/ADL) - exp(-abs(z - v_st * t_step) / ADL)))
            end
        else
            if compressive
                strainTH_par = @. factor_lt * strain_f * (exp(-z / ADL) - 0.5 * (exp(-(z + v_st * t_step)/ADL) + exp(-abs(z - v_st * t_step) / ADL) * tanh((z - v_st * t_step) * Factor_tanh)))
            else
                strainTH_par = @. factor_lt * strain_f * (exp(-z / ADL) - 0.5 * (exp(-(z + v_st * t_step)/ADL) - exp(-abs(z - v_st * t_step) / ADL) * tanh((z - v_st * t_step) * Factor_tanh)))
            end
        end
    else
        strainTH_par = @. - 2 * C12 / C11 * strainTH_per
    end

    if !orthogonal_strain_zero
        strainTH_par = @. 1 * strainTH_par
    else
        strainTH_par = @. 0 * strainTH_par
    end


    if t_step <= 0
        strainTH_per = strainTH_per.*0
        strainTH_par = strainTH_par .*0
    end



    # Add the layer non strain
    strainTH_per = push!(strainTH_per, 0)
    strainTH_par = push!(strainTH_par, 0)
    push!(z, z[end] + Thickness_Crystal_nostrain)

    thickness_strain[end] = Thickness_Crystal_nostrain
    thickness_strain .*= 1e6

    ISD_a = strainTH_per
    ISD_b = strainTH_par
    ISD_c = strainTH_par
    x_ISD = z

    return (; x_ISD, ISD_a, ISD_b, ISD_c, thickness_strain)
end


# Strain model of Lings et al., J. Phys.: Condens. Matter 18, 9231 (2006)
# (arXiv:cond-mat/0504220), section III.

# The equations that lings_model() gives to the solver: fills `du` with how
# fast each value in `u` is changing.
#
# `u` has one column per depth. u[1, i] is the plasma density there, as a
# fraction of the initial density at the surface, and u[2, i] is the
# temperature rise in K.
#
# Two things change them:
# - Diffusion spreads plasma and heat out towards neighbouring depths. Nothing
#   leaves through either end of the grid.
# - Recombination removes plasma, quickly where it's dense and slowly where
#   it's dilute, and turns it into heat.
function lings_rhs!(du, u, p, t)
    (; Dp, Dt, k_auger, heat, dz) = p
    N = size(u, 2)

    @inbounds for i in 1:N
        l = i == 1 ? 2 : i - 1
        r = i == N ? N - 1 : i + 1
        recombination = k_auger * u[1, i]^3
        du[1, i] = Dp * (u[1, l] - 2 * u[1, i] + u[1, r]) / dz^2 - recombination
        du[2, i] = Dt * (u[2, l] - 2 * u[2, i] + u[2, r]) / dz^2 + heat * recombination
    end

    return nothing
end

# Tells the solver which values each rate in lings_rhs!() depends on, as a
# sparse matrix with a 1 for every (rate, value) pair. Each rate only depends
# on its own depth and the two next to it. The solver is much faster when it
# knows that.
function lings_sparsity(N)
    rows = Int[]
    cols = Int[]
    for i in 1:N, j in max(i - 1, 1):min(i + 1, N)
        # The density and temperature rates at point i depend on the density
        # and the temperature at point j, respectively
        append!(rows, (2i - 1, 2i))
        append!(cols, (2j - 1, 2j))
    end
    for i in 1:N
        # Auger heating: the temperature rate depends on the density
        push!(rows, 2i)
        push!(cols, 2i - 1)
    end

    return sparse(rows, cols, ones(length(rows)), 2N, 2N)
end

# G[i] is the area under the profile `g` from the surface to grid point i.
# The average of `g` over a layer is then
# (G at the bottom - G at the top) / thickness.
function lings_cumulative!(G, g, dz)
    G[1] = 0
    @inbounds for i in 2:length(g)
        G[i] = G[i - 1] + dz * (g[i - 1] + g[i]) / 2
    end
    return G
end

# The area under `g` from the surface to any depth `x`, not just the grid
# points. `g` is zero beyond the end of the grid.
#
# A wave is reflected at the surface with its sign flipped. That's handled by
# treating the profile as if it continued above the surface with the opposite
# sign, which makes the area the same at -x and +x.
@inline function lings_integral(g, G, dz, x)
    x = abs(x)
    i = floor(Int, x / dz)
    i >= length(g) - 1 && return @inbounds G[end]
    h = x - i * dz
    @inbounds G[i + 1] + g[i + 1] * h + (g[i + 2] - g[i + 1]) * h^2 / (2 * dz)
end

"""
    lings_model(; thickness=300, Thickness_Crystal_strain_um=50, step_in_depth_um=0.1,
                laser_wl=800, Q_l=4e-3, abs_depth_l_nm=200, time_step_ps=800,
                v_sl=8433, v_st=5800, factor_lt=1,
                D_p=18, D_t=0.8, A=3.8e-31, α_t=4.08e-5, α_p=-1.3e-24,
                E_g=1.12, C_l=1.66,
                Anisotropic=false, orthogonal_strain_zero=false,
                reltol=1e-6, abstol=1e-8, n_times=400, dz_nm=nothing)

Strain profile from the model of Lings et al., J. Phys.: Condens. Matter 18,
9231 (2006) (arXiv:cond-mat/0504220). It takes the same geometry and laser
arguments as [`Thomsen_model`](@ref) and returns the same NamedTuple
(`x_ISD`, `ISD_a`, `ISD_b`, `ISD_c`, `thickness_strain`).

Unlike the Thomsen model, the heat doesn't appear instantly and doesn't stay
where it is:

1. The laser creates an electron-hole plasma of density `n`, and heats the
   lattice by `T` with part of its energy.
2. The plasma and the heat diffuse into the crystal. The plasma recombines
   (Auger recombination), which turns the rest of the energy into heat:

       ∂n/∂t = D_p ∂²n/∂z² - A n³
       ∂T/∂t = D_t ∂²T/∂z² + A n³ E_g / C_l

3. The heat and the plasma both strain the lattice, by `ε_e = α_t T + α_p n`.
   Every change of `ε_e` launches a sound wave in each direction.

With `α_p = 0`, `A = 0` and no diffusion this is the Thomsen model with a
bipolar pulse.

`ISD_a` is the strain along the surface normal, with waves travelling at
`v_sl`. The paper stops there. As in `Thomsen_model`, the in-plane strain
(`ISD_b`, `ISD_c`) is `factor_lt` times the same thing with waves travelling
at `v_st`. `Anisotropic=true` sets it to `-2 C12/C11 * ISD_a` instead, and
`orthogonal_strain_zero=true` sets it to zero.

The strained region is cut into layers of `step_in_depth_um`, followed by one
unstrained layer for the rest of the crystal. Each layer gets the average
strain over its thickness. The pulses are assumed not to have left the
strained region.

# Arguments
Geometry and laser:
- `thickness`, `Thickness_Crystal_strain_um`, `step_in_depth_um`: in µm.
- `laser_wl`: laser wavelength in nm.
- `abs_depth_l_nm`: absorption depth of the laser in nm.
- `Q_l`: absorbed fluence in J/cm². Reflection losses are not applied.
- `time_step_ps`: time after the laser pulse in ps.
- `v_sl`, `v_st`: longitudinal and transverse sound speeds in m/s.

Material (the defaults are for Si):
- `D_p`: diffusion constant of the plasma in cm²/s.
- `D_t`: diffusion constant of heat in cm²/s.
- `A`: Auger recombination coefficient in cm⁶/s.
- `α_t`: strain per K of heating (Φβ in the paper). The default is the value
  used by `Thomsen_model`.
- `α_p`: strain per unit of plasma density, in cm³. Negative for Si, where the
  plasma makes the lattice contract.
- `E_g`: band gap in eV.
- `C_l`: heat capacity of the lattice in J/(K cm³).

Accuracy (the defaults should rarely need changing):
- `reltol`, `abstol`: tolerances of the solver for the diffusion equations.
- `n_times`: how many times between 10 fs and `time_step_ps` the change of
  `ε_e` is turned into waves.
- `dz_nm`: depth grid spacing for the diffusion equations, by default 1/50 of
  the absorption depth.
"""
function lings_model(; thickness=300, Thickness_Crystal_strain_um=50,
                     step_in_depth_um=0.1, laser_wl=800, Q_l=4e-3,
                     abs_depth_l_nm=200, time_step_ps=800,
                     v_sl=8433, v_st=5800, factor_lt=1,
                     D_p=18, D_t=0.8, A=3.8e-31, α_t=4.08e-5, α_p=-1.3e-24,
                     E_g=1.12, C_l=1.66,
                     Anisotropic=false, orthogonal_strain_zero=false,
                     reltol=1e-6, abstol=1e-8, n_times=400, dz_nm=nothing)
    if Thickness_Crystal_strain_um > thickness
        throw(ArgumentError("Thickness_Crystal_strain_um must not be larger than thickness"))
    end

    # Everything below is in SI units
    eV = 1.602176634e-19
    ζ = abs_depth_l_nm * 1e-9
    t = time_step_ps * 1e-12
    E_p = 1239.8 / laser_wl * eV
    Eg = E_g * eV
    Cl = C_l * 1e6            # J/(K m³)
    Dp = D_p * 1e-4           # m²/s
    Dt = D_t * 1e-4
    A_si = A * 1e-12          # m⁶/s
    αp = α_p * 1e-6           # m³
    Q = Q_l * 1e4             # J/m²

    # Output layers
    step = step_in_depth_um * 1e-6
    n_layers = round(Int, Thickness_Crystal_strain_um / step_in_depth_um)
    edges = step .* (0:n_layers)
    bulk_um = thickness - n_layers * step_in_depth_um
    has_bulk = bulk_um > 1e-9

    per = zeros(n_layers)
    par = zeros(n_layers)

    if t > 0 && n_layers > 0
        # Grid for the diffusion equations. Beyond its end the equilibrium
        # strain is taken to be zero.
        dz = dz_nm === nothing ? ζ / 50 : dz_nm * 1e-9
        L = min(thickness * 1e-6, 25 * ζ + 8 * sqrt(max(Dp, Dt) * t))
        N = max(ceil(Int, L / dz) + 1, 3)
        z = dz .* (0:(N - 1))

        # Solve the diffusion equations, see lings_rhs!()
        n0 = Q / (E_p * ζ)
        u0 = zeros(2, N)
        @. u0[1, :] = exp(-z / ζ)
        @. u0[2, :] = (E_p - Eg) / Cl * n0 * u0[1, :]
        # The solver works in ps rather than s so that its time steps are
        # numbers of a reasonable size
        ps = 1e-12
        params = (; Dp=Dp * ps, Dt=Dt * ps, k_auger=A_si * n0^2 * ps, heat=Eg * n0 / Cl, dz)
        # Times (in ps) at which we need the solution, from 10 fs to t
        t_ps = float(time_step_ps)
        times = t_ps > 0.01 ? exp.(range(log(0.01), log(t_ps), n_times)) : [t_ps]
        times[end] = t_ps

        f = ODEFunction(lings_rhs!; jac_prototype=lings_sparsity(N))
        sol = solve(ODEProblem(f, u0, (0.0, t_ps), params), FBDF();
                    saveat=times, reltol, abstol)
        if !SciMLBase.successful_retcode(sol)
            error("Solving the diffusion equations failed: $(sol.retcode)")
        end

        # Equilibrium strain ε_e on the grid, and its integral over depth
        equilibrium_strain!(g, u) = @views @. g = α_t * u[2, :] + αp * n0 * u[1, :]
        g = equilibrium_strain!(zeros(N), u0)
        G = lings_cumulative!(similar(g), g, dz)
        g_prev = zero(g)
        G_prev = zero(G)

        # Sums over the changes of ε_e of their integrals from 0 to each layer
        # edge, shifted by the distance travelled since: [forward, backward]
        # for each sound speed.
        speeds = (v_sl, v_st)
        W = [zeros(n_layers + 1) for _ in 1:4]

        function add_waves!(s)
            # The change from (g_prev, G_prev) to (g, G) happened at time s
            for (k, v) in enumerate(speeds)
                c = v * (t - s)
                Wf, Wb = W[2k - 1], W[2k]
                @inbounds for j in eachindex(edges)
                    e = edges[j]
                    Wf[j] += lings_integral(g, G, dz, e - c) - lings_integral(g_prev, G_prev, dz, e - c)
                    Wb[j] += lings_integral(g, G, dz, e + c) - lings_integral(g_prev, G_prev, dz, e + c)
                end
            end
        end

        # The initial jump of ε_e at t = 0
        add_waves!(0.0)

        s_prev = 0.0
        for (s_ps, u) in zip(sol.t, sol.u)
            s = s_ps * ps
            copyto!(g_prev, g)
            copyto!(G_prev, G)
            equilibrium_strain!(g, u)
            lings_cumulative!(G, g, dz)

            # Attribute the change to the middle of the interval
            add_waves!((s_prev + s) / 2)
            s_prev = s
        end

        # Layer averages: ε_e - (forward + backward) / 2
        strain(k) = [(lings_integral(g, G, dz, edges[j + 1]) - lings_integral(g, G, dz, edges[j])
                      - (W[2k - 1][j + 1] - W[2k - 1][j] + W[2k][j + 1] - W[2k][j]) / 2) / step
                     for j in 1:n_layers]
        per = strain(1)
        par = factor_lt .* strain(2)
    end

    if Anisotropic
        C11 = 16.6e11
        C12 = 6.4e11
        par = @. -2 * C12 / C11 * per
    end
    if orthogonal_strain_zero
        par = zero(par)
    end

    x_ISD = collect(edges[1:(end - 1)] .+ step / 2)
    thickness_strain = fill(float(step_in_depth_um), n_layers)
    if has_bulk
        push!(x_ISD, (n_layers * step_in_depth_um + bulk_um / 2) * 1e-6)
        push!(thickness_strain, bulk_um)
        per = vcat(per, 0.0)
        par = vcat(par, 0.0)
    end

    return (; x_ISD, ISD_a=per, ISD_b=par, ISD_c=copy(par), thickness_strain)
end

"""
Definition of the Strain in the crystal

"""
function Bend_crystal_profile(thickness; n_layers=3, #step_layer=100_000_0,
        Strain_Val_a = 0.0, Strain_Val_b = 0.000, Strain_Val_c = 0.000,
        Interfase_Val_a = 10_000_0, Interfase_Val_b = 10_000_0, Interfase_Val_c = 10_000_0,
        cdepth_a = 500, cdepth_b = 500, cdepth_c = 500, Compressed_strain1 = false,
        Strain_Val_a2 = 0.0, Strain_Val_b2 = 0.0, Strain_Val_c2 = 0.0,
        Interfase_Val_a2 = 10_000_0, Interfase_Val_b2 = 10_000_0, Interfase_Val_c2 = 10_000_0,
        cdepth_a2 = 500, cdepth_b2 = 500, cdepth_c2 = 500, Compressed_strain2 = false)

    
    thickness_layer = thickness * 10^4  # Thickness to Angstrom
    step_layer = thickness_layer / n_layers

    n_steps_layers = round(Int, thickness_layer / step_layer) #Calculation of the number of layers

    # generation of the net
    x_ISD = if n_steps_layers == 1
        [thickness_layer]
    else
        range(1, thickness_layer, n_steps_layers)
    end


    #Front Surface
    R_coefficient_exp_a = 1/(10*Interfase_Val_a)
    R_coefficient_exp_b = 1/(10*Interfase_Val_b)
    R_coefficient_exp_c = 1/(10*Interfase_Val_c)

    #Rear surface
    R_coefficient_exp_a2 = 1/(10*Interfase_Val_a2)
    R_coefficient_exp_b2 = 1/(10*Interfase_Val_b2)
    R_coefficient_exp_c2 = 1/(10*Interfase_Val_c2)

#   #expansive strain
    ISD_a = @. 2 * Strain_Val_a * exp(-R_coefficient_exp_a * x_ISD)
    ISD_b = @. 2 * Strain_Val_b * exp(-R_coefficient_exp_b * x_ISD)
    ISD_c = @. 2 * Strain_Val_c * exp(-R_coefficient_exp_c * x_ISD)


#####For the future is the laser hits in the back of the crystal
    #surface strain thermal
    x_ISD_rev = reverse(x_ISD)
    ISD_a = @. ISD_a - 2 * Strain_Val_a2 * exp(-R_coefficient_exp_a2 *x_ISD_rev) 
    ISD_b = @. ISD_b - 2 * Strain_Val_b2 * exp(-R_coefficient_exp_b2 * x_ISD_rev) 
    ISD_c = @. ISD_c - 2 * Strain_Val_c2 * exp(-R_coefficient_exp_c2 * x_ISD_rev)

    #Bipolar waves
    #First wave
    R_coefficient_a = Interfase_Val_a/2
    R_coefficient_b = Interfase_Val_b/2
    R_coefficient_c = Interfase_Val_c/2

    #second wave
    R_coefficient_a2 = Interfase_Val_a2/2
    R_coefficient_b2 = Interfase_Val_b2/2
    R_coefficient_c2 = Interfase_Val_c2/2


    ISD_steps = step_layer * ones(n_steps_layers)
    ISD_steps *= 1e-4

    print(x_ISD)

    
    return (; x_ISD, ISD_a, ISD_b, ISD_c, thickness_strain=ISD_steps)
end



 
