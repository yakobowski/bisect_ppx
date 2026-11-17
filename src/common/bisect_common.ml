(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



(* Basic types and file [bisect*.coverage] file identifier. Shared with the
   reporter. *)

type instrumented_file = {
  filename : string;
  points : int array;
  counts : int array;
}

type coverage = (string, instrumented_file) Hashtbl.t

type test_hits = {
  test_names : string array;
  sets : int array array;
  hits : (string * int array) list;
}

let no_test_hits = {test_names = [||]; sets = [|[||]|]; hits = []}

let coverage_file_identifier = "BISECT-COVERAGE-6"

let coverage_file_identifier_v4 = "BISECT-COVERAGE-4"

(* Hash table on sorted test sets, hashing all the elements (the polymorphic
   [Hashtbl.hash] only looks at the first few). *)
module Set_table = Hashtbl.Make (struct
  type t = int array

  let equal (a : t) (b : t) =
    Array.length a = Array.length b &&
    begin
      let rec loop i = i < 0 || (a.(i) = b.(i) && loop (i - 1)) in
      loop (Array.length a - 1)
    end

  let hash (a : t) =
    Array.fold_left (fun h x -> (h * 65599) + x) (Array.length a) a
    land max_int
end)



(* Output functions for the [bisect*.coverage] file format, version 6.

   The format is binary. Integers are unsigned LEB128 varints: 7 bits per byte,
   high bit set on all bytes but the last. Point offsets are written as
   zig-zag-encoded deltas from the previous offset, as they mostly increase.
   Strings are a varint length and the bytes. After the identifier:

   - The number of source files, and for each: its name, the number of points,
     the point offsets, and the visit counts (one per point).
   - The test names: a count, then the names.
   - The test sets: a count, then each set, sorted. Set 0 is the empty set. A
     set is written either as [(size lsl 1)] followed by the deltas between
     consecutive ids (the first from 0), or as [(bytes lsl 1) lor 1] followed by
     a bitset (test [id] is bit [id land 7] of byte [id lsr 3]), whichever is
     smaller.
   - The per-test hits: a count of source files, and for each: its position in
     the list of source files above, and the runs of the indices of the sets of
     the tests that visited each point: a count of runs, then for each run the
     set index and the number of consecutive points. A source file without hits
     was only visited by test 0: its visited points are those with a non-zero
     count.

   Points visited by the same tests (e.g., all the points of a function body)
   share one set, so the sets table stays much smaller than the points. *)

let write_varint buffer n =
  let n = ref n in
  while !n land (lnot 0x7f) <> 0 do
    Buffer.add_char buffer (Char.unsafe_chr ((!n land 0x7f) lor 0x80));
    n := !n lsr 7
  done;
  Buffer.add_char buffer (Char.unsafe_chr !n)

let zigzag n =
  (n lsl 1) lxor (n asr (Sys.int_size - 1))

let write_string buffer s =
  write_varint buffer (String.length s);
  Buffer.add_string buffer s

let write_array write_element buffer a =
  write_varint buffer (Array.length a);
  Array.iter (write_element buffer) a

let write_list write_element buffer l =
  write_varint buffer (List.length l);
  List.iter (write_element buffer) l

let write_instrumented_file buffer {filename; points; counts} =
  write_string buffer filename;
  write_varint buffer (Array.length points);
  let previous = ref 0 in
  Array.iter (fun offset ->
    write_varint buffer (zigzag (offset - !previous));
    previous := offset)
    points;
  write_array write_varint buffer counts

let varint_size n =
  let rec loop n size = if n < 0x80 then size else loop (n lsr 7) (size + 1) in
  loop n 1

let write_set buffer set =
  let length = Array.length set in
  let bitset_bytes =
    if length = 0 then 0 else (set.(length - 1) lsr 3) + 1 in
  let list_bytes =
    let previous = ref 0 in
    Array.fold_left (fun size id ->
      let delta = id - !previous in
      previous := id;
      size + varint_size delta)
      0 set
  in
  if length > 0 && bitset_bytes < list_bytes then begin
    let bits = Bytes.make bitset_bytes '\000' in
    Array.iter (fun id ->
      let byte = id lsr 3 in
      Bytes.set bits byte
        (Char.unsafe_chr
          (Char.code (Bytes.get bits byte) lor (1 lsl (id land 7)))))
      set;
    write_varint buffer ((bitset_bytes lsl 1) lor 1);
    Buffer.add_bytes buffer bits
  end
  else begin
    write_varint buffer (length lsl 1);
    let previous = ref 0 in
    Array.iter (fun id -> write_varint buffer (id - !previous); previous := id)
      set
  end

(* Consecutive points often share their set: the indices are written as runs,
   [(set index, length)]. *)
let write_file_hits file_index buffer (filename, per_point) =
  write_varint buffer (Hashtbl.find file_index filename);
  let length = Array.length per_point in
  let runs = ref [] in
  let start = ref 0 in
  for i = 1 to length do
    if i = length || per_point.(i) <> per_point.(!start) then begin
      runs := (per_point.(!start), i - !start) :: !runs;
      start := i
    end
  done;
  write_list (fun buffer (set, run) ->
    write_varint buffer set;
    write_varint buffer run)
    buffer (List.rev !runs)

let write_coverage_list ?(tests = no_test_hits) coverage =
  let buffer = Buffer.create 4096 in
  Buffer.add_string buffer coverage_file_identifier;
  write_list write_instrumented_file buffer coverage;
  write_array write_string buffer tests.test_names;
  write_array write_set buffer tests.sets;
  let file_index = Hashtbl.create 17 in
  List.iteri (fun index {filename; _} -> Hashtbl.replace file_index filename index)
    coverage;
  let hits =
    List.filter (fun (filename, _) -> Hashtbl.mem file_index filename)
      tests.hits
  in
  write_list (write_file_hits file_index) buffer hits;
  Buffer.contents buffer



(* Accumulated visit counts. This is used only by the native and ReScript
   runtimes. It is idly linked as part of this module into the PPX and reporter,
   as well, but not used by them. *)

let coverage : coverage Lazy.t =
  lazy (Hashtbl.create 17)



(* Per-test tracking, used only by the runtimes.

   Test 0 is the whole process: its name is [$BISECT_TEST_NAME], or empty, in
   which case the reporter derives one from the location of the [.coverage]
   file. {!begin_test} starts a new test, {!end_test} returns to test 0.

   Each file keeps, for each point, the epoch in which the point was last
   logged. The epoch changes at each test boundary, so a point is logged at most
   once per test run: logging costs one comparison per visit, and the logs only
   grow with the number of distinct points visited by each test. *)

module Vec = struct
  type t = {mutable data : int array; mutable length : int}

  let create () = {data = [||]; length = 0}

  let push v x =
    if v.length = Array.length v.data then begin
      let data = Array.make (max 64 (2 * v.length)) 0 in
      Array.blit v.data 0 data 0 v.length;
      v.data <- data
    end;
    Array.unsafe_set v.data v.length x;
    v.length <- v.length + 1

  let clear v =
    v.data <- [||];
    v.length <- 0
end

type file_log = {
  last_epoch : int array;
  logged_tests : Vec.t;
  logged_points : Vec.t;
}

let file_logs : (string, file_log) Hashtbl.t Lazy.t =
  lazy (Hashtbl.create 17)

let process_test_name () =
  match Sys.getenv_opt "BISECT_TEST_NAME" with
  | Some name -> name
  | None -> ""

(* Names of the tests started so far, most recent first; test 0 is last. *)
let test_names : string list ref = ref []

let test_count = ref 0

let current_test = ref 0

let epoch = ref 0

let ensure_process_test () =
  if !test_count = 0 then begin
    test_names := [process_test_name ()];
    test_count := 1
  end

let begin_test name =
  ensure_process_test ();
  test_names := name :: !test_names;
  current_test := !test_count;
  incr test_count;
  incr epoch

let end_test () =
  current_test := 0;
  incr epoch

let register_file ~filename ~points =
  let filename =
    if Filename.check_suffix filename ".re.ml" then
      Filename.chop_suffix filename ".ml"
    else
      filename
  in
  ensure_process_test ();
  let counts = Array.make (Array.length points) 0 in
  let log = {
    last_epoch = Array.make (Array.length points) (-1);
    logged_tests = Vec.create ();
    logged_points = Vec.create ();
  } in
  let coverage = Lazy.force coverage in
  if not (Hashtbl.mem coverage filename) then begin
    Hashtbl.add coverage filename {filename; points; counts};
    Hashtbl.replace (Lazy.force file_logs) filename log
  end;
  let last_epoch = log.last_epoch in
  `Visit (fun index ->
    let current_count = counts.(index) in
    if current_count < max_int then
      counts.(index) <- current_count + 1;
    let e = !epoch in
    if Array.unsafe_get last_epoch index <> e then begin
      Array.unsafe_set last_epoch index e;
      Vec.push log.logged_tests !current_test;
      Vec.push log.logged_points index
    end)



let reset_counters () =
  Hashtbl.iter begin fun _ {counts; _} ->
    match Array.length counts with
    | 0 -> ()
    | n -> Array.fill counts 0 (n - 1) 0
  end
    (Lazy.force coverage);
  Hashtbl.iter begin fun _ log ->
    Array.fill log.last_epoch 0 (Array.length log.last_epoch) (-1);
    Vec.clear log.logged_tests;
    Vec.clear log.logged_points
  end
    (Lazy.force file_logs)



(** Helpers for serializing the coverage data in {!coverage}. *)

let flatten_coverage coverage =
  Hashtbl.fold (fun _ file acc -> file::acc) coverage []

(* Tests that were started several times under the same name are merged: each
   name gets the id of its first occurrence, and ids are then renumbered
   densely. *)
let canonical_test_ids () =
  let names = Array.of_list (List.rev !test_names) in
  let first_id = Hashtbl.create 17 in
  let unique = ref [] in
  let unique_count = ref 0 in
  let canonical =
    Array.map (fun name ->
      match Hashtbl.find_opt first_id name with
      | Some id -> id
      | None ->
        let id = !unique_count in
        Hashtbl.add first_id name id;
        unique := name :: !unique;
        incr unique_count;
        id)
      names
  in
  Array.of_list (List.rev !unique), canonical

let sort_uniq_ints a =
  let l = Array.to_list a |> List.sort_uniq compare in
  Array.of_list l

(* Interning of the test sets of the points, set 0 being the empty set. *)
type set_interner = {
  ids : int Set_table.t;
  mutable sets : int array list; (* Most recent first. *)
  mutable count : int;
}

let create_interner () =
  let interner = {ids = Set_table.create 64; sets = []; count = 0} in
  Set_table.add interner.ids [||] 0;
  interner.sets <- [[||]];
  interner.count <- 1;
  interner

let intern interner set =
  match Set_table.find_opt interner.ids set with
  | Some id -> id
  | None ->
    let id = interner.count in
    Set_table.add interner.ids set id;
    interner.sets <- set :: interner.sets;
    interner.count <- id + 1;
    id

let file_hits interner canonical point_count log =
  let ids_count = Array.make point_count 0 in
  for i = 0 to log.logged_points.length - 1 do
    let p = log.logged_points.data.(i) in
    ids_count.(p) <- ids_count.(p) + 1
  done;
  let per_point = Array.map (fun n -> Array.make n 0) ids_count in
  let filled = Array.make point_count 0 in
  for i = 0 to log.logged_points.length - 1 do
    let p = log.logged_points.data.(i) in
    per_point.(p).(filled.(p)) <- canonical.(log.logged_tests.data.(i));
    filled.(p) <- filled.(p) + 1
  done;
  Array.map
    (fun ids ->
      intern interner (if Array.length ids <= 1 then ids else sort_uniq_ints ids))
    per_point

(* When no test was started, all visits belong to the process test, and the
   counts already tell which points it visited: the per-point data is then
   omitted, and the reporter derives it from the counts. This is the case of
   processes started by a test launcher, named with [$BISECT_TEST_NAME]. *)
let runtime_test_hits () =
  ensure_process_test ();
  let test_names, canonical = canonical_test_ids () in
  let interner = create_interner () in
  let hits =
    if !test_count = 1 then [] else
    Hashtbl.fold begin fun filename (file : instrumented_file) acc ->
      match Hashtbl.find_opt (Lazy.force file_logs) filename with
      | None -> acc
      | Some log ->
        (filename,
          file_hits interner canonical (Array.length file.points) log) :: acc
    end
      (Lazy.force coverage) []
  in
  ({test_names; sets = Array.of_list (List.rev interner.sets); hits}
    : test_hits)

let runtime_data_to_string () =
  match flatten_coverage (Lazy.force coverage) with
  | [] ->
    None
  | data ->
    Some (write_coverage_list ~tests:(runtime_test_hits ()) data)

let write_coverage ?tests coverage =
  write_coverage_list ?tests (flatten_coverage coverage)

let prng =
  Random.State.make_self_init () [@coverage off]

let random_filename ~prefix =
  prefix ^
  (string_of_int (abs (Random.State.int prng 1000000000))) ^
  ".coverage"
