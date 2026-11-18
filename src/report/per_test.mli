(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



(** Queries on which tests visited which lines. *)

val lines_tests :
  sets:int array array ->
  points:int array ->
  per_point:int array ->
  source:string ->
    (int * int list) list
(** [lines_tests ~sets ~points ~per_point ~source] is, for each line of the file
    [source] holding at least one point, sorted by line: the line number and the
    sorted ids of the tests that visited at least one of its points. [sets] and
    [per_point] are as in {!Bisect_common.test_hits}. *)

val output :
  coverage_files:string list ->
  coverage_paths:string list ->
  source_paths:string list ->
  ignore_missing_files:bool ->
  files:string list ->
  lines:int list ->
  list:bool ->
  by_test:bool ->
  points:bool ->
  expect:string list ->
  do_not_expect:string list ->
    unit
(** With [~list], prints one line per test: the number of points it visited and
    its name, sorted by name.

    Otherwise prints, for each line holding at least one point, of the source
    files [~files] (all of them if empty), restricted to [~lines] if not empty:
    [FILE:LINE], the number of tests that visited at least one point of the
    line, and their names, all separated by tabs. A count of 0 means that the
    line is instrumented but not covered.

    With [~by_test], prints instead, for each of these source files and each
    test that visited it: the test name, the file, and the covered lines as
    ranges [a-b,c-d], separated by tabs.

    With [~points], prints instead one row per point of these files (and lines):
    [FILE:LINE:COLUMN] (1-based byte column of the point, i.e. of the start of
    the instrumented expression), its visit count, the number of tests that
    visited it and their names, separated by tabs. *)
