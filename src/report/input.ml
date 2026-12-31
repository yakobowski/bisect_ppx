(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



(* Searching for .coverage files. *)

(* Recursively finds all files in [directory] that match [filename_filter]. *)
let list_recursively filename_filter directory =
  let rec list_recursively directory file_accumulator =
    Sys.readdir directory
    |> Array.fold_left begin fun file_accumulator entry ->
      let entry_path = Filename.concat directory entry in
      match Sys.is_directory entry_path with
      | true ->
        list_recursively entry_path file_accumulator
      | false ->
        if filename_filter entry then
          entry_path::file_accumulator
        else
          file_accumulator
      | exception Sys_error _ ->
        file_accumulator
    end
      file_accumulator
  in
  list_recursively directory []

(* Non-recursively lists all files in [directory] that match
   [filename_filter]. This is used when searching the current directory, assumed
   to be the project root, for [.coverage] files. It is better not to search
   recursively in this case, to avoid listing [_opam] or [node_modules]. *)
let list_non_recursively filename_filter directory =
  Sys.readdir directory
  |> Array.to_list
  |> List.filter filename_filter

let is_coverage_file filename =
  Filename.check_suffix filename ".coverage"

let list_coverage_files files_on_command_line coverage_search_paths =
  (* If there are files on the command line, or coverage search directories
     specified, use those. Otherwise, search for files in ./, ./_build, and/or
     the esy sandbox. During the search, we look for files with extension
     .coverage. *)
  let individual_files, coverage_search_paths =
    match files_on_command_line, coverage_search_paths with
    | [], [] ->
      let files =
        list_non_recursively is_coverage_file Filename.current_dir_name in
      let paths =
        match Sys.getenv "cur__target_dir" with
        | directory -> [directory; "_build"]
        | exception Not_found ->
          match Util.find_dune_workspace_root () with
          | None -> ["_build"]
          | Some workspace -> [Filename.concat workspace "_build"]
      in
      files, paths

    | _ ->
      files_on_command_line, coverage_search_paths
  in

  let all_coverage_files =
    coverage_search_paths
    |> List.filter Sys.file_exists
    |> List.filter Sys.is_directory
    |> List.map (fun directory -> list_recursively is_coverage_file directory)
    |> List.flatten
    |> (@) individual_files
  in

  (* Display feedback about where coverage files were found. *)
  begin
    match files_on_command_line, coverage_search_paths with
  | [], [] | _, _::_ ->
    all_coverage_files
    |> List.map Filename.dirname
    |> List.sort_uniq String.compare
    |> List.map (fun directory -> directory ^ Filename.dir_sep)
    |> List.iter (Util.info "found *.coverage files in '%s'")
  | _ ->
    ()
  end;

  if all_coverage_files = [] then
    let line_1 = "no *.coverage files found"
    and line_2 = "Hint: is the code under test linked into the test suite?"
    and line_3 = "Hint: did the tests run?"
    in
    Util.fatal "%s" (String.concat "\n" [line_1; line_2; line_3])
  else
    all_coverage_files



(* Sanity checking with --expect and --do-not-expect. *)

let strip_extensions filename =
  let dirname, basename = Filename.(dirname filename, basename filename) in
  let basename =
    (* Use [String.index] rather than [String.rindex] in case some of the files
       have extensions like .pp.ml. *)
    match String.index basename '.' with
    | index -> String.sub basename 0 index
    | exception Not_found -> basename
  in
  Filename.concat dirname basename

let is_source_file filename =
  List.exists (fun extension -> Filename.check_suffix filename extension)
    [".ml"; ".re"; ".mll"; ".mly"]

let list_expected_files paths =
  paths
  |> List.map (fun path ->
    if Filename.(check_suffix path dir_sep) then
      list_recursively is_source_file path
    else
      [path])
  |> List.flatten
  |> List.sort_uniq String.compare

let filtered_expected_files expect do_not_expect =
  let expected_files = list_expected_files expect in
  let excluded_files = list_expected_files do_not_expect in
  expected_files
  |> List.filter (fun path -> not (List.mem path excluded_files))
  (* Not the fastest way to subtract the files. *)

let assert_expected_sources_are_present present_files expect do_not_expect =
  let present_files = List.map strip_extensions present_files in
  filtered_expected_files expect do_not_expect
  |> List.iter (fun file ->
    if not (List.mem (strip_extensions file) present_files) then
      Util.fatal "expected file '%s' is not included in the report" file)



(* Reading a single .coverage file. *)

(* ReScript emits ASTs with absolute paths to source files, and these absolute
   paths end up in [.coverage] files. Try to convert absolute paths to relative
   paths by stripping off a prefix that matches the current directory. *)
let get_relative_path file =
  if Filename.is_relative file then
    file
  else
    let cwd = Sys.getcwd () in
    let cwd_end = String.length cwd in
    let sep_length = String.length Filename.dir_sep in
    let sep_end = sep_length + cwd_end in
    try
      if String.sub file 0 cwd_end = cwd &&
          String.sub file cwd_end sep_length = Filename.dir_sep then
        String.sub file sep_end (String.length file - sep_end)
      else
        file
    with Invalid_argument _ ->
      file

let junk channel =
  try ignore (input_char channel)
  with End_of_file -> ()

let read_int buffer channel =
  Buffer.clear buffer;
  let rec loop () =
    match input_char channel with
    | exception End_of_file -> ()
    | ' ' -> ()
    | c -> Buffer.add_char buffer c; loop ()
  in
  loop ();
  int_of_string (Buffer.contents buffer)

let read_string buffer channel =
  let length = read_int buffer channel in
  let string = really_input_string channel length in
  junk channel;
  string

let read_array read_element buffer channel =
  let length = read_int buffer channel in
  Array.init length (fun _index -> read_element buffer channel)

let read_list read_element buffer channel =
  read_array read_element buffer channel |> Array.to_list

let read_instrumented_file buffer channel =
  let filename = read_string buffer channel |> get_relative_path in
  let points = read_array read_int buffer channel in
  let counts = read_array read_int buffer channel in
  Bisect_common.{filename; points; counts}

let read_coverage buffer channel =
  read_list read_instrumented_file buffer channel

(* Version 6: binary, see [Bisect_common]. The whole file is read at once. *)
let read_v6 channel =
  let data =
    really_input_string channel (in_channel_length channel - pos_in channel) in
  let length = String.length data in
  let pos = ref 0 in
  let byte () =
    if !pos >= length then raise End_of_file;
    let c = Char.code (String.unsafe_get data !pos) in
    incr pos;
    c
  in
  let varint () =
    let rec loop shift acc =
      let b = byte () in
      let acc = acc lor ((b land 0x7f) lsl shift) in
      if b land 0x80 = 0 then acc
      else if shift >= Sys.int_size - 7 then failwith "varint"
      else loop (shift + 7) acc
    in
    loop 0 0
  in
  (* Each element takes at least one byte: a larger count means truncation. *)
  let count () =
    let n = varint () in
    if n > length - !pos then raise End_of_file;
    n
  in
  let string () =
    let n = count () in
    let s = String.sub data !pos n in
    pos := !pos + n;
    s
  in
  let array element = let n = count () in Array.init n (fun _ -> element ()) in
  let unzigzag z = (z lsr 1) lxor (- (z land 1)) in
  let instrumented_file () =
    let filename = string () |> get_relative_path in
    let previous = ref 0 in
    let points =
      array (fun () ->
        let offset = !previous + unzigzag (varint ()) in
        previous := offset;
        offset)
    in
    let counts = array varint in
    Bisect_common.{filename; points; counts}
  in
  let set () =
    let tag = varint () in
    if tag land 1 = 0 then begin
      let previous = ref 0 in
      Array.init (tag lsr 1) (fun _ ->
        let id = !previous + varint () in
        previous := id;
        id)
    end
    else begin
      let bytes = tag lsr 1 in
      if bytes > length - !pos then raise End_of_file;
      let ids = ref [] in
      for byte = bytes - 1 downto 0 do
        let c = Char.code data.[!pos + byte] in
        for bit = 7 downto 0 do
          if c land (1 lsl bit) <> 0 then ids := ((byte lsl 3) lor bit) :: !ids
        done
      done;
      pos := !pos + bytes;
      Array.of_list !ids
    end
  in
  let files = array instrumented_file in
  let test_names = array string in
  let sets = array set in
  let set_count = Array.length sets in
  let file_hits () =
    let file = varint () in
    if file >= Array.length files then failwith "file index";
    let {Bisect_common.filename; points; _} = files.(file) in
    let per_point = Array.make (Array.length points) 0 in
    let position = ref 0 in
    for _ = 1 to count () do
      let index = varint () in
      let run = varint () in
      if index >= set_count || run > Array.length per_point - !position then
        failwith "set run";
      Array.fill per_point !position run index;
      position := !position + run
    done;
    filename, per_point
  in
  let files = Array.to_list files in
  let hits = Array.to_list (array file_hits) in
  Array.iter (Array.iter (fun id ->
    if id >= Array.length test_names then failwith "test id")) sets;
  files, Bisect_common.{test_names; sets; hits}

let read ~coverage_file =
  let channel =
    try open_in_bin coverage_file
    with Sys_error message ->
      Util.fatal "cannot open coverage file '%s': %s" coverage_file message
  in
  try
    let magic_number_in_file =
      really_input_string
        channel (String.length Bisect_common.coverage_file_identifier)
    in
    let result =
      if magic_number_in_file = Bisect_common.coverage_file_identifier then
        read_v6 channel
      else if magic_number_in_file = Bisect_common.coverage_file_identifier_v4
      then begin
        junk channel;
        let buffer = Buffer.create 4096 in
        read_coverage buffer channel, Bisect_common.no_test_hits
      end
      else
        Util.fatal "coverage file '%s' has invalid file header" coverage_file
    in
    close_in_noerr channel;
    result

  with
  | End_of_file ->
    Util.fatal "coverage file '%s' is truncated" coverage_file
  | Sys_error message ->
    Util.fatal "cannot read coverage file '%s': %s" coverage_file message
  | Failure _ ->
    Util.fatal "cannot read coverage file '%s': bad integer" coverage_file
  | exn ->
    close_in_noerr channel;
    raise exn



(* Finding all the .coverage files, reading them, and accumulating visit
   counts. *)

let saturating_add x y =
  if ((x > 0) && (y > 0) && (x > max_int - y)) then
    max_int
  else if ((x < 0) && (y < 0) && (x < min_int - y)) then
    min_int
  else
    x + y

let elementwise_saturating_add xs ys =
  let longer, shorter =
    if Array.length xs >= Array.length ys then
      xs, ys
    else
      ys, xs
  in
  let result = Array.copy longer in
  shorter |> Array.iteri (fun index v ->
    result.(index) <- saturating_add v result.(index));
  result

(* Accumulation of the per-test data across [.coverage] files.

   Tests are identified by name across files: one BaT/BTV test typically runs
   several instrumented processes, each writing its own [.coverage] file under
   the same test name.

   During the merge, each point accumulates its own test ids, so that the cost
   only depends on the number of ids, whatever the structure of the data. A
   point starts as a growable vector of global test ids. An id is appended only
   if it differs from the last one, which removes the duplicates coming from
   consecutive files of the same test without any sorting; only the points that
   received an id out of order are sorted at the end. A point whose vector grows
   beyond 1/64 of the tests known so far (and 8 ids) switches to a bitset over
   the test ids, which is smaller from then on: memory is thus bounded by
   (points * tests / 8) bytes, plus the sparse points.

   At the end, the sets of the points are hash-consed into the table of
   distinct sets of [Bisect_common.test_hits]. *)

module Vec = struct
  type t = {mutable data : int array; mutable length : int}

  let create () = {data = [||]; length = 0}

  let push v x =
    if v.length = Array.length v.data then begin
      let data = Array.make (max 4 (2 * v.length)) 0 in
      Array.blit v.data 0 data 0 v.length;
      v.data <- data
    end;
    v.data.(v.length) <- x;
    v.length <- v.length + 1
end

type point_acc = {
  mutable ids : Vec.t;
  mutable unsorted : bool;
  mutable bits : Bytes.t; (* Empty while the point is sparse. *)
}

type tests_accumulator = {
  id_of_name : (string, int) Hashtbl.t;
  mutable names : string list; (* Most recent first. *)
  mutable count : int;
  files : (string, point_acc array ref) Hashtbl.t;
}

let create_accumulator () =
  {id_of_name = Hashtbl.create 17; names = []; count = 0;
    files = Hashtbl.create 17}

let global_id acc name =
  match Hashtbl.find_opt acc.id_of_name name with
  | Some id -> id
  | None ->
    let id = acc.count in
    Hashtbl.add acc.id_of_name name id;
    acc.names <- name :: acc.names;
    acc.count <- id + 1;
    id

let new_point_acc () =
  {ids = Vec.create (); unsorted = false; bits = Bytes.empty}

let file_points acc filename point_count =
  let points =
    match Hashtbl.find_opt acc.files filename with
    | Some points -> points
    | None ->
      let points = ref [||] in
      Hashtbl.add acc.files filename points;
      points
  in
  let length = Array.length !points in
  if length < point_count then begin
    let previous = !points in
    points :=
      Array.init point_count (fun index ->
        if index < length then previous.(index) else new_point_acc ())
  end;
  !points

(* A sparse id costs a word (64 bits), a bitset one bit per test: switch once
   the ids exceed 1/64 of the tests. [min_sparse_ids] avoids switching while
   few tests are known. *)
let dense_ratio = 64

let min_sparse_ids = 8

let set_bit (point : point_acc) id =
  let byte = id lsr 3 in
  if byte >= Bytes.length point.bits then begin
    let bits =
      Bytes.make (max (byte + 1) (2 * Bytes.length point.bits)) '\000' in
    Bytes.blit point.bits 0 bits 0 (Bytes.length point.bits);
    point.bits <- bits
  end;
  let c = Char.code (Bytes.unsafe_get point.bits byte) in
  Bytes.unsafe_set point.bits byte (Char.unsafe_chr (c lor (1 lsl (id land 7))))

let make_dense (point : point_acc) =
  let ids = point.ids in
  point.bits <- Bytes.make 1 '\000';
  for i = 0 to ids.length - 1 do
    set_bit point ids.data.(i)
  done;
  point.ids <- Vec.create ()

let add_test_id acc (point : point_acc) id =
  if Bytes.length point.bits > 0 then
    set_bit point id
  else begin
    let v = point.ids in
    if v.length = 0 then
      Vec.push v id
    else begin
      let last = v.data.(v.length - 1) in
      if id <> last then begin
        if id < last then point.unsorted <- true;
        Vec.push v id;
        if v.length >= min_sparse_ids && v.length * dense_ratio > acc.count
        then
          make_dense point
      end
    end
  end

(* The name of the process test (test 0) when [$BISECT_TEST_NAME] was not set:
   the directory of the [.coverage] file. *)
let default_test_name coverage_file =
  Filename.dirname coverage_file

let accumulate_tests ?test_name acc ~coverage_file files tests =
  let default_name = default_test_name coverage_file in
  let local_to_global =
    match test_name, tests.Bisect_common.test_names with
    | Some name, [||] -> [|global_id acc name|]
    | Some name, names -> Array.map (fun _ -> global_id acc name) names
    | None, [||] -> [|global_id acc default_name|]
    | None, names ->
      Array.map (fun name ->
        global_id acc (if name = "" then default_name else name)) names
  in
  let hits = Hashtbl.create 17 in
  List.iter (fun (filename, per_point) ->
    Hashtbl.replace hits filename per_point) tests.hits;
  List.iter begin fun Bisect_common.{filename; counts; _} ->
    let point_count = Array.length counts in
    let points = file_points acc filename point_count in
    match Hashtbl.find_opt hits filename with
    | Some per_point ->
      Array.iteri (fun index set ->
        if index < point_count then
          let point = points.(index) in
          Array.iter (fun local ->
            add_test_id acc point local_to_global.(local)) tests.sets.(set))
        per_point
    | None ->
      (* Only the process test visited this file (e.g., v4 file, or no test
         started in the process): its visited points are given by the
         counts. *)
      let id = local_to_global.(0) in
      Array.iteri (fun index count ->
        if count > 0 then add_test_id acc points.(index) id) counts
  end
    files

let point_set (point : point_acc) =
  if Bytes.length point.bits > 0 then begin
    let ids = ref [] in
    for byte = Bytes.length point.bits - 1 downto 0 do
      let c = Char.code (Bytes.get point.bits byte) in
      if c <> 0 then
        for bit = 7 downto 0 do
          if c land (1 lsl bit) <> 0 then ids := ((byte lsl 3) lor bit) :: !ids
        done
    done;
    Array.of_list !ids
  end
  else begin
    let ids = Array.sub point.ids.data 0 point.ids.length in
    if point.unsorted then
      Array.of_list (List.sort_uniq compare (Array.to_list ids))
    else
      ids
  end

(* Hash-conses the sets of the points, then numbers the sets by decreasing
   number of points, so that the most frequent sets get the shortest
   indices. *)
let finish_tests acc : Bisect_common.test_hits =
  let test_names = Array.of_list (List.rev acc.names) in
  let set_ids = Bisect_common.Set_table.create 1024 in
  let sets = ref [] in
  let set_count = ref 0 in
  let intern set =
    match Bisect_common.Set_table.find_opt set_ids set with
    | Some index -> index
    | None ->
      let index = !set_count in
      Bisect_common.Set_table.add set_ids set index;
      sets := set :: !sets;
      incr set_count;
      index
  in
  ignore (intern [||]);
  let hits =
    Hashtbl.fold (fun filename points result ->
      let per_point =
        Array.map (fun point ->
          let set = point_set point in
          if set = [||] then 0 else intern set)
          !points
      in
      (filename, per_point)::result)
      acc.files []
  in
  let sets = Array.of_list (List.rev !sets) in
  let uses = Array.make (Array.length sets) 0 in
  List.iter (fun (_, per_point) ->
    Array.iter (fun set -> uses.(set) <- uses.(set) + 1) per_point)
    hits;
  (* The empty set stays first. *)
  uses.(0) <- max_int;
  let order = Array.init (Array.length sets) (fun index -> index) in
  Array.stable_sort (fun a b -> compare uses.(b) uses.(a)) order;
  let renumbered = Array.make (Array.length sets) 0 in
  Array.iteri (fun rank index -> renumbered.(index) <- rank) order;
  let sets = Array.map (fun index -> sets.(index)) order in
  let hits =
    List.map (fun (filename, per_point) ->
      filename, Array.map (fun set -> renumbered.(set)) per_point)
      hits
  in
  {test_names; sets; hits}

let load
    ~test_name ~with_tests ~coverage_files ~coverage_paths ~expect
    ~do_not_expect =

  (* This corresponds to the run-time coverage data ([val coverage]) in
     [src/common/bisect_common.ml], except that it is accumulated (below) over
     all the [.coverage] files found by the reporter, which would
     typically come from multiple instances of the runtime. *)
  let coverage : (string, Bisect_common.instrumented_file) Hashtbl.t =
    Hashtbl.create 17 in
  let tests = create_accumulator () in

  list_coverage_files coverage_files coverage_paths
  |> List.iter begin fun coverage_file ->

    (* Read coverage from one [.coverage] file, containing data for multiple
       source files. Other [.coverage] files may also have data for some of the
       same source files, so we need to accumulate the visit counts. *)
    let files, file_tests = read ~coverage_file in
    files
    |> List.iter begin fun Bisect_common.{filename; points; counts} ->
      let counts =
        match Hashtbl.find coverage filename with
        | file ->
          (* Counts are added point by point: this only makes sense for the
             same instrumentation (same source, and not the output of
             [bisect-ppx-report diff], which removes points). *)
          if file.points <> points then
            Util.fatal
              "coverage file '%s' has other points than the previous files \
               for '%s' (other version of the source, or output of diff?)"
              coverage_file filename;
          elementwise_saturating_add counts file.counts
        | exception Not_found -> counts
      in
      Hashtbl.replace coverage filename {filename; points; counts}
    end;
    if with_tests then
      accumulate_tests ?test_name tests ~coverage_file files file_tests

  end;

  (* Check that all source files specified with [--expect] are present in the
     resulting accumulated coverage data. *)
  let present_files =
    Hashtbl.fold (fun filename _ acc -> filename::acc) coverage [] in
  assert_expected_sources_are_present present_files expect do_not_expect;

  coverage, tests

let load_coverage ~coverage_files ~coverage_paths ~expect ~do_not_expect =
  fst
    (load ~test_name:None ~with_tests:false ~coverage_files ~coverage_paths ~expect
      ~do_not_expect)

let load_coverage_with_tests
    ?test_name ~coverage_files ~coverage_paths ~expect ~do_not_expect () =
  let coverage, tests =
    load ~test_name ~with_tests:true ~coverage_files ~coverage_paths ~expect
      ~do_not_expect
  in
  coverage, finish_tests tests
