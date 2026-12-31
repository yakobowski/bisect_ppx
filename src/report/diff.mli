(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



(** Difference of coverage: the points reached by some tests and not by
    others. *)

type selection = {
  prefixes : string list; (** Tests whose name starts with one of these. *)
  name_files : string list; (** Files of exact test names, one per line. *)
}
(** A set of tests, by name. *)

val difference :
  keep:selection ->
  against:selection ->
  minus:Bisect_common.coverage list ->
  Bisect_common.coverage * Bisect_common.test_hits ->
    Bisect_common.coverage * Bisect_common.test_hits
(** [difference ~keep ~against ~minus (coverage, tests)] is the coverage of
    the tests selected by [~keep] (all tests if [~keep] is empty), restricted to
    the points that no test selected by [~against] visited (by default, no other
    test), nor any of the coverage data [~minus].

    The points visited by those subtracted tests or data are removed; the other
    points keep their counts if a kept test visited them, and get a zero count
    otherwise. Files left without points are removed. The tests of the result
    are the kept tests. *)

val output :
  to_file:string ->
  keep:selection ->
  against:selection ->
  minus_files:string list ->
  coverage_files:string list ->
  coverage_paths:string list ->
    unit
(** Loads the coverage files, computes their {!difference} with the coverage
    files [~minus_files] and writes it to [~to_file]. *)
