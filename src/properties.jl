
export body_fields
body_fields(o) = [ t.name => t.value
                for p in o.body
                for l in p
                for t in l.tokens ## trycatch? assumes all lines!!!
                if t isa Token && !(t.name in [:literal, :delimiter])  ]

function _getindex(x::Vector{<:AbstractToken},k::Symbol,default=nothing) 
    i=findfirst(x->variable(x)==k,x)
    i === nothing ? default : value(x[i])
end

function _getindex(x::Vector{<:Pair{K}},k::K,default=nothing) where K
    i=findfirst(x->x.first==k,x)
    i === nothing ? default : x[i].second
end

function _delete!(x::Vector{<:Pair{K}},k::K,default=nothing) where K
    i=findfirst(x->x.first==k,x)
    i === nothing ? x : deleteat!(x,i)
end
