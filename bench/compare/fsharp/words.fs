open System
open System.Collections.Generic
open System.IO

let counts = Dictionary<string, int>()

for w in File.ReadAllText(Environment.GetCommandLineArgs().[1]).Split([| ' '; '\n' |], StringSplitOptions.RemoveEmptyEntries) do
    match counts.TryGetValue w with
    | true, c -> counts.[w] <- c + 1
    | _ -> counts.[w] <- 1

printfn "%d" counts.Count

counts
|> Seq.sortWith (fun a b ->
    if a.Value <> b.Value then compare b.Value a.Value
    else String.CompareOrdinal(a.Key, b.Key))
|> Seq.truncate 10
|> Seq.iter (fun e -> printfn "%s %d" e.Key e.Value)
