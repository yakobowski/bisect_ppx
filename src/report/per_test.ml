(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



(* Byte offsets of the beginning of each line of [filename]. *)
let line_starts filename =
  let channel =
    try open_in_bin filename
    with Sys_error message ->
      Util.fatal "cannot open source file '%s': %s" filename message
  in
  let starts = ref [0] in
  (try
    while true do
      ignore (input_line channel);
      starts := pos_in channel :: !starts
    done
  with End_of_file -> ());
  close_in_noerr channel;
  Array.of_list (List.rev !starts)

(* 1-based number of the line containing [offset]: the last line starting at or
   before it. *)
let line_of_offset starts offset =
  let rec search low high =
    if low >= high then low
    else
      let middle = (low + high + 1) / 2 in
      if starts.(middle) <= offset then search middle high
      else search low (middle - 1)
  in
  search 0 (Array.length starts - 1) + 1

(* For each line that has at least one point, the sorted ids of the tests that
   visited any of its points. *)
let lines_tests ~sets ~points ~per_point ~source =
  let starts = line_starts source in
  let lines = Hashtbl.create 64 in
  Array.iteri begin fun index offset ->
    let line = line_of_offset starts offset in
    let ids = Option.value (Hashtbl.find_opt lines line) ~default:[] in
    let ids =
      if index < Array.length per_point then
        Array.fold_left (fun ids id -> id :: ids) ids sets.(per_point.(index))
      else
        ids
    in
    Hashtbl.replace lines line ids
  end
    points;
  Hashtbl.fold (fun line ids acc -> (line, List.sort_uniq compare ids)::acc)
    lines []
  |> List.sort compare

let list_tests (tests : Bisect_common.test_hits) =
  let visited = Array.make (Array.length tests.test_names) 0 in
  List.iter (fun (_, per_point) ->
    Array.iter (fun set ->
      Array.iter (fun id -> visited.(id) <- visited.(id) + 1) tests.sets.(set))
      per_point)
    tests.hits;
  tests.test_names
  |> Array.mapi (fun id name -> name, visited.(id))
  |> Array.to_list
  |> List.sort compare
  |> List.iter (fun (name, count) -> Printf.printf "%i\t%s\n" count name)

(* "a-b,c-d" for sorted, distinct line numbers. *)
let ranges lines =
  let buffer = Buffer.create 64 in
  let add first last =
    if Buffer.length buffer > 0 then Buffer.add_char buffer ',';
    Printf.bprintf buffer "%i-%i" first last
  in
  let rec loop first last = function
    | [] -> add first last
    | line :: rest when line = last + 1 -> loop first line rest
    | line :: rest -> add first last; loop line line rest
  in
  (match lines with [] -> () | line :: rest -> loop line line rest);
  Buffer.contents buffer

(* For one source file, one row per test: the test, the file, and the ranges of
   lines it covered. *)
let print_by_test names filename lines_tests =
  let per_test = Hashtbl.create 64 in
  List.iter (fun (line, ids) ->
    List.iter (fun id ->
      let previous = Option.value (Hashtbl.find_opt per_test id) ~default:[] in
      Hashtbl.replace per_test id (line :: previous))
      ids)
    lines_tests;
  Hashtbl.fold (fun id lines acc -> (names.(id), List.rev lines)::acc)
    per_test []
  |> List.sort compare
  |> List.iter (fun (name, lines) ->
    Printf.printf "%s\t%s\t%s\n" name filename (ranges lines))

let print_by_line names filename lines_tests =
  List.iter begin fun (line, ids) ->
    Printf.printf "%s:%i\t%i" filename line (List.length ids);
    List.map (fun id -> names.(id)) ids
    |> List.sort String.compare
    |> List.iter (Printf.printf "\t%s");
    print_newline ()
  end
    lines_tests

(* One row per point: FILE:LINE:COLUMN (1-based byte column), visit count,
   number of tests and their names. *)
let print_points names filename ~sets ~(file : Bisect_common.instrumented_file)
    ~per_point ~source ~lines =
  let starts = line_starts source in
  Array.iteri begin fun index offset ->
    let line = line_of_offset starts offset in
    if lines = [] || List.mem line lines then begin
      let column = offset - starts.(line - 1) + 1 in
      let count =
        if index < Array.length file.counts then file.counts.(index) else 0 in
      let ids =
        if index < Array.length per_point then sets.(per_point.(index))
        else [||]
      in
      Printf.printf "%s:%i:%i\t%i\t%i" filename line column count
        (Array.length ids);
      Array.to_list ids
      |> List.map (fun id -> names.(id))
      |> List.sort String.compare
      |> List.iter (Printf.printf "\t%s");
      print_newline ()
    end
  end
    file.points

let output
    ~coverage_files ~coverage_paths ~source_paths ~ignore_missing_files ~files
    ~lines ~list ~by_test ~points ~expect ~do_not_expect =
  let coverage, tests =
    Input.load_coverage_with_tests
      ~coverage_files ~coverage_paths ~expect ~do_not_expect ()
  in
  if list then
    list_tests tests
  else begin
    let names = tests.test_names in
    tests.hits
    |> List.filter (fun (filename, _) -> files = [] || List.mem filename files)
    |> List.sort compare
    |> List.iter begin fun (filename, per_point) ->
      match Hashtbl.find_opt coverage filename with
      | None -> ()
      | Some (file : Bisect_common.instrumented_file) ->
        match
          Util.find_source_file
            ~source_roots:source_paths ~ignore_missing_files ~filename
        with
        | None -> ()
        | Some source when points ->
          print_points names filename ~sets:tests.sets ~file ~per_point ~source
            ~lines
        | Some source ->
          let lines_tests =
            lines_tests ~sets:tests.sets ~points:file.points ~per_point ~source
            |> List.filter (fun (line, _) -> lines = [] || List.mem line lines)
          in
          if by_test then print_by_test names filename lines_tests
          else print_by_line names filename lines_tests
    end
  end
