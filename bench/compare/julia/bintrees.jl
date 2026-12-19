using Printf

struct Node
    left::Union{Node,Nothing}
    right::Union{Node,Nothing}
end

make(d::Int) = d > 0 ? Node(make(d - 1), make(d - 1)) : Node(nothing, nothing)

check(n::Node) = n.left === nothing ? 1 : 1 + check(n.left) + check(n.right)

function main()
    min_depth = 4
    max_depth = length(ARGS) > 0 ? parse(Int, ARGS[1]) : 10
    max_depth = max(max_depth, min_depth + 2)
    stretch = max_depth + 1
    @printf("stretch tree of depth %d\t check: %d\n", stretch, check(make(stretch)))
    long_lived = make(max_depth)
    for d in min_depth:2:max_depth
        iterations = 1 << (max_depth - d + min_depth)
        total = 0
        for _ in 1:iterations
            total += check(make(d))
        end
        @printf("%d\t trees of depth %d\t check: %d\n", iterations, d, total)
    end
    @printf("long lived tree of depth %d\t check: %d\n", max_depth, check(long_lived))
end

main()
