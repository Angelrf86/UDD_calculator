"""
    rdp_indices(x, ys, tol) -> Vector{Int}

Ramer–Douglas–Peucker simplification of the curves `ys` (a tuple of vectors,
all sampled at the same points `x`). Returns the sorted indices of the points
to keep. The deviation of a point from a segment is measured vertically
(`|y - line(x)|`) rather than perpendicularly, so that `x` and `y` can have
different units, and is the maximum over all the curves in `ys`. So every
dropped point lies within `tol` of the piecewise-linear curve through the kept
points, for all curves.

The last two arguments are only used internally for the recursion: the
segment `i:j` currently being simplified, and the mask of points to keep.
"""
function rdp_indices(x::AbstractVector, ys::Tuple, tol::Real,
                     (i, j)=(1, length(x)), keep=falses(length(x)))
    if !all(length(y) == length(x) for y in ys)
        throw(ArgumentError("All curves must have the same length as x"))
    end

    if isempty(x)
        return Int[]
    end

    keep[i] = keep[j] = true

    if j - i >= 2
        dx = x[j] - x[i]
        max_dev = -one(float(eltype(x)))
        max_k = 0
        for k in (i + 1):(j - 1)
            # Fraction along the segment, guarding against zero-width segments
            f = dx == 0 ? zero(dx) : (x[k] - x[i]) / dx
            dev = maximum(abs(y[k] - (y[i] + f * (y[j] - y[i]))) for y in ys)
            if dev > max_dev
                max_dev = dev
                max_k = k
            end
        end

        if max_dev > tol
            rdp_indices(x, ys, tol, (i, max_k), keep)
            rdp_indices(x, ys, tol, (max_k, j), keep)
        end
    end

    return findall(keep)
end

"""
    simplify_profile(pulse; tol=1e-8)

Reduce the number of layers in a strain profile (the `pulse` NamedTuple
returned by e.g. `Thomsen_model` or `Bipolar_with_surface_exp`) using the
Ramer–Douglas–Peucker algorithm, so that `laue_strain`/`bragg_strain` run
faster. Large regions with flat strain get merged into a single layer.

`tol` is the absolute tolerance in strain units (applied to each of `ISD_a`,
`ISD_b` and `ISD_c`).

The layers are piecewise constant, so the RDP keypoints are turned back into
layers like this:
- Every layer RDP keeps is copied over unchanged.
- The layers between two keypoints are within `tol` of the straight line
  joining the keypoints. They are merged into contiguous groups, enough that the
  line changes by at most `2 * tol` over each group. A flat run becomes one
  layer, and a sloped run gets one layer per `2 * tol` of strain change. Each merged
  layer's thickness is the sum of its group's thicknesses, and its strain is the
  thickness-weighted mean.

So every original layer's strain is within about `2 * tol` of the merged layer
that replaces it.

Only the first `length(pulse.thickness_strain)` entries of the strain arrays
are used, because those are all the simulations use (`Thomsen_model` returns
one more strain value than thicknesses). The returned NamedTuple has the same
fields (`x_ISD`, `ISD_a`, `ISD_b`, `ISD_c`, `thickness_strain`), all of the same
length. Each merged layer's `x_ISD` is the thickness-weighted mean of the
`x_ISD` values in its group.
"""
function simplify_profile(pulse; tol::Real=1e-8)
    if tol <= 0
        throw(ArgumentError("tol must be positive, got $(tol)"))
    end

    thickness = pulse.thickness_strain
    n = length(thickness)
    a = pulse.ISD_a[1:n]
    b = pulse.ISD_b[1:n]
    c = pulse.ISD_c[1:n]
    x_ISD = pulse.x_ISD[1:n]

    # Use the layer centres as the x coordinate, they're consistent with the
    # thicknesses that actually go into the simulation.
    depth = cumsum(thickness) .- thickness ./ 2

    keep = rdp_indices(depth, (a, b, c), tol)

    new_x = Float64[]
    new_a = Float64[]
    new_b = Float64[]
    new_c = Float64[]
    new_t = Float64[]

    function push_group!(r)
        t = thickness[r]
        T = sum(t)
        # Fall back to a plain mean if the group has zero total thickness
        w = T > 0 ? t ./ T : fill(1 / length(r), length(r))
        push!(new_x, sum(w .* x_ISD[r]))
        push!(new_a, sum(w .* a[r]))
        push!(new_b, sum(w .* b[r]))
        push!(new_c, sum(w .* c[r]))
        push!(new_t, T)
    end

    for (m, k1) in enumerate(keep)
        push_group!(k1:k1)
        m == length(keep) && break

        k2 = keep[m + 1]
        run = (k1 + 1):(k2 - 1)
        isempty(run) && continue

        span = max(abs(a[k2] - a[k1]), abs(b[k2] - b[k1]), abs(c[k2] - c[k1]))
        n_groups = clamp(ceil(Int, span / (2 * tol)), 1, length(run))
        # Split the run into n_groups contiguous groups of roughly equal size
        edges = round.(Int, range(first(run) - 1, last(run), n_groups + 1))
        for g in 1:n_groups
            push_group!((edges[g] + 1):edges[g + 1])
        end
    end

    return (; x_ISD=new_x, ISD_a=new_a, ISD_b=new_b, ISD_c=new_c, thickness_strain=new_t)
end
