(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



val load_coverage :
  coverage_files:string list ->
  coverage_paths:string list ->
  expect:string list ->
  do_not_expect:string list ->
    Bisect_common.coverage
(** Loads the given [~coverage_files], and any [.coverage] files found under the
    given [~coverage_paths]. Returns the per-source coverage data, accumulated
    across all the [.coverage] files.

    [~expect] is a list of expected source files and/or source directories that
    should appear in the returned coverage data. [~do_not_expect] subtracts some
    files and directories from [~expect].

    Any I/O errors that occur during this function are considered fatal, as the
    [.coverage] files have already been found. Failure to open such a file is
    probably a permissions error, a race condition with another process, or
    another serious and unusual condition. A missing source file, relative to
    the set given by [~expect], is also a fatal error, because the user has
    explicitly stated that the source file should be represented in the
    report. *)

val load_coverage_with_tests :
  ?test_name:string ->
  coverage_files:string list ->
  coverage_paths:string list ->
  expect:string list ->
  do_not_expect:string list ->
  unit ->
    Bisect_common.coverage * Bisect_common.test_hits
(** Same as {!load_coverage}, but also accumulates which tests visited each
    point. Tests are identified by name across the [.coverage] files, so that
    the files of the several processes of one test are merged. The process
    test of a file whose name is empty ([$BISECT_TEST_NAME] unset), and all the
    visits of a v4 file, are named after the directory of the [.coverage] file.
    [~test_name] renames every test of every input to that name, merging them
    into a single test.

    The cost is linear in the size of the per-test data when the files of each
    test are consecutive in the search order (e.g., one directory per test). *)
