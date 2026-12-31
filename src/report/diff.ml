(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



type selection = {
  prefixes : string list;
  name_files : string list;
}

let is_empty {prefixes; name_files} = prefixes = [] && name_files = []

(* The predicate on test names of [selection]. *)
let matcher {prefixes; name_files} =
  let names = Hashtbl.create 64 in
  List.iter begin fun file ->
    let channel =
      try open_in file
      with Sys_error message ->
        Util.fatal "cannot open test list '%s': %s" file message
    in
    (try
      while true do
        let name = String.trim (input_line channel) in
        if name <> "" then Hashtbl.replace names name ()
      done
    with End_of_file -> ());
    close_in_noerr channel
  end
    name_files;
  let has_prefix name prefix =
    String.length name >= String.length prefix &&
    String.sub name 0 (String.length prefix) = prefix
  in
  fun name -> Hashtbl.mem names name || List.exists (has_prefix name) prefixes

let difference ~keep ~against ~minus (coverage, (tests : Bisect_common.test_hits))
    =
  let names = tests.test_names in
  let kept =
    if is_empty keep then Array.map (fun _ -> true) names
    else Array.map (matcher keep) names
  in
  if not (Array.exists (fun k -> k) kept) then
    Util.fatal "no test matches the kept tests";
  let subtracted =
    if is_empty against then Array.map not kept
    else begin
      let matches = matcher against in
      Array.mapi begin fun id name ->
        let subtracted = matches name in
        if subtracted && kept.(id) then
          Util.fatal "test '%s' is both kept and subtracted" name;
        subtracted
      end
        names
    end
  in

  (* New ids: the kept tests, in their original order. *)
  let new_id = Array.make (Array.length names) (-1) in
  let kept_names = ref [] in
  let kept_count = ref 0 in
  Array.iteri begin fun id name ->
    if kept.(id) then begin
      new_id.(id) <- !kept_count;
      incr kept_count;
      kept_names := name :: !kept_names
    end
  end
    names;
  let test_names = Array.of_list (List.rev !kept_names) in

  (* For each set of the input: whether a subtracted test is in it, and the
     index of its kept tests in the new table of sets. *)
  let interned = Bisect_common.Set_table.create 1024 in
  let new_sets = ref [] in
  let new_set_count = ref 0 in
  let intern set =
    match Bisect_common.Set_table.find_opt interned set with
    | Some index -> index
    | None ->
      let index = !new_set_count in
      Bisect_common.Set_table.add interned set index;
      new_sets := set :: !new_sets;
      incr new_set_count;
      index
  in
  ignore (intern [||]);
  let set_info =
    Array.map begin fun set ->
      let has_subtracted = Array.exists (fun id -> subtracted.(id)) set in
      let kept_ids =
        Array.to_list set
        |> List.filter (fun id -> kept.(id))
        |> List.map (fun id -> new_id.(id))
        |> Array.of_list
      in
      has_subtracted, intern kept_ids
    end
      tests.sets
  in
  let per_file = Hashtbl.create 64 in
  List.iter (fun (filename, per_point) ->
    Hashtbl.replace per_file filename per_point) tests.hits;

  (* Whether the [~minus] data visited the point at [offset] of [filename]. *)
  let minus_visited =
    let visited = Hashtbl.create 64 in
    List.iter begin fun (minus : Bisect_common.coverage) ->
      Hashtbl.iter begin fun filename (file : Bisect_common.instrumented_file) ->
        let offsets =
          match Hashtbl.find_opt visited filename with
          | Some offsets -> offsets
          | None ->
            let offsets = Hashtbl.create 256 in
            Hashtbl.add visited filename offsets;
            offsets
        in
        Array.iteri (fun index offset ->
          if index < Array.length file.counts && file.counts.(index) > 0 then
            Hashtbl.replace offsets offset ())
          file.points
      end
        minus
    end
      minus;
    fun filename ->
      match Hashtbl.find_opt visited filename with
      | None -> fun _ -> false
      | Some offsets -> Hashtbl.mem offsets
  in

  let result = Hashtbl.create (Hashtbl.length coverage) in
  let hits = ref [] in
  Hashtbl.iter begin fun filename (file : Bisect_common.instrumented_file) ->
    let minus_visited = minus_visited filename in
    let point_set index =
      match Hashtbl.find_opt per_file filename with
      | Some per_point when index < Array.length per_point ->
        set_info.(per_point.(index))
      | Some _ -> false, 0
      (* No per-test data for the file: only test 0 visited it, as in
         [Bisect_common.test_hits]. *)
      | None ->
        if index < Array.length file.counts && file.counts.(index) > 0 then
          subtracted.(0), (if kept.(0) then intern [|new_id.(0)|] else 0)
        else
          false, 0
    in
    let points = ref [] in
    Array.iteri begin fun index offset ->
      let has_subtracted, set = point_set index in
      if not has_subtracted && not (minus_visited offset) then begin
        let count =
          if set = 0 || index >= Array.length file.counts then 0
          else file.counts.(index)
        in
        points := (offset, count, set) :: !points
      end
    end
      file.points;
    if !points <> [] then begin
      let points = Array.of_list (List.rev !points) in
      let offsets = Array.map (fun (offset, _, _) -> offset) points in
      let counts = Array.map (fun (_, count, _) -> count) points in
      Hashtbl.replace result filename
        Bisect_common.{filename; points = offsets; counts};
      hits := (filename, Array.map (fun (_, _, set) -> set) points) :: !hits
    end
  end
    coverage;
  let sets = Array.of_list (List.rev !new_sets) in
  result, Bisect_common.{test_names; sets; hits = !hits}

let output
    ~to_file ~keep ~against ~minus_files ~coverage_files ~coverage_paths =
  let input =
    Input.load_coverage_with_tests
      ~coverage_files ~coverage_paths ~expect:[] ~do_not_expect:[] ()
  in
  let minus =
    List.map (fun file ->
      Input.load_coverage
        ~coverage_files:[file] ~coverage_paths:[] ~expect:[] ~do_not_expect:[])
      minus_files
  in
  let coverage, tests = difference ~keep ~against ~minus input in
  let data = Bisect_common.write_coverage ~tests coverage in
  Util.mkdirs (Filename.dirname to_file);
  let channel = open_out_bin to_file in
  try
    output_string channel data;
    close_out channel
  with exn ->
    close_out_noerr channel;
    raise exn
