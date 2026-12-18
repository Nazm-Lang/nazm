let () =
  let text = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all in
  let counts = Hashtbl.create 65536 in
  List.iter
    (fun w ->
      if w <> "" then
        match Hashtbl.find_opt counts w with
        | Some n -> Hashtbl.replace counts w (n + 1)
        | None -> Hashtbl.add counts w 1)
    (String.split_on_char ' ' (String.map (fun c -> if c = '\n' then ' ' else c) text));
  let all = Hashtbl.fold (fun w n acc -> (w, n) :: acc) counts [] in
  let sorted =
    List.sort (fun (w1, n1) (w2, n2) -> if n1 <> n2 then compare n2 n1 else compare w1 w2) all
  in
  Printf.printf "%d\n" (Hashtbl.length counts);
  List.iteri (fun i (w, n) -> if i < 10 then Printf.printf "%s %d\n" w n) sorted
