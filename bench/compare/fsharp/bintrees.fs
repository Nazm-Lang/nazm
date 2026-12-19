open System

type Node =
    | Leaf
    | Branch of Node * Node

let rec make depth =
    if depth > 0 then Branch(make (depth - 1), make (depth - 1)) else Branch(Leaf, Leaf)

let rec check node =
    match node with
    | Branch(Leaf, _) -> 1L
    | Branch(l, r) -> 1L + check l + check r
    | Leaf -> 0L

let argv = Environment.GetCommandLineArgs()
let minDepth = 4
let maxDepth = max (if argv.Length > 1 then int argv.[1] else 10) (minDepth + 2)
let stretch = maxDepth + 1
printfn "stretch tree of depth %d\t check: %d" stretch (check (make stretch))
let longLived = make maxDepth

for d in minDepth .. 2 .. maxDepth do
    let iterations = 1L <<< (maxDepth - d + minDepth)
    let mutable total = 0L
    for _ in 1L .. iterations do
        total <- total + check (make d)
    printfn "%d\t trees of depth %d\t check: %d" iterations d total

printfn "long lived tree of depth %d\t check: %d" maxDepth (check longLived)
