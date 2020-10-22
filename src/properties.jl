
export body_fields
body_fields(o) = [ t.name => t.value
                for p in o.body
                for l in p
                for t in l.tokens ## trycatch? assumes all lines!!!
                if t isa Token && !(t.name in [:literal, :delimiter])  ]


function _haskey(k::K, x::Vector{<:Pair{K}}) where K
    for e in x
        e.first == k && return true
    end
    false
end

function _getindex(x::Vector{<:AbstractToken},k::Symbol,default=nothing) 
    i=findfirst(x->variable(x)==k,x)
    i === nothing ? default : value(x[i])
end

function _getindex(x::Vector{<:Pair{K}},k::K,default=nothing) where K
    i=findfirst(x->x.first==k,x)
    i === nothing ? default : x[i].second
end

function _setindex!(x::Vector{Pair{K,V}},v,k::K) where {K,V}
    i=findfirst(x->x.first==k,x)
    if i === nothing
        push!(x, k => v)
    else
        x[i] = k => convert(V,v)
    end
end

function _delete!(x::Vector{<:Pair{K}},k::K,default=nothing) where K
    i=findfirst(x->x.first==k,x)
    i === nothing ? x : deleteat!(x,i)
end

Base.getindex(x::OrgEntry, property::Symbol, a...) =
    _getindex(x.properties, property, a...)

Base.getindex(x::AbstractTrie{Int,OrgEntry}, property::Symbol, a...) =
    getindex(get(x), property, a...)

Base.setindex!(x::OrgEntry, v, property::Symbol) =
    _setindex!(x.properties, v, property)

Base.setindex!(x::AbstractTrie{Int,OrgEntry}, v, property::Symbol) =
    setindex!(get(x), v, property)
