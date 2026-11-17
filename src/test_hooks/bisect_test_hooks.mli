(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



(** Per-test coverage hooks for test runners.

    A test runner calls {!begin_test} and {!end_test} around each test, so that
    the [.coverage] file records which tests visited each point. This library
    does not depend on the runtime: linking it into a binary that is not
    instrumented only records the test names, and writes nothing.

    Test runners that must also build without this version of Bisect_ppx can
    depend on it through a dune [select], falling back to no-op hooks when
    [bisect_ppx.test_hooks] is not installed. *)

val begin_test : string -> unit
(** [begin_test name] attributes the next visits to the test [name], until
    {!end_test}. Tests started several times with the same name are merged. *)

val end_test : unit -> unit
(** Attributes the next visits to the process itself again. *)
