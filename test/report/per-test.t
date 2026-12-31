Per-test coverage: which tests visited each line.

  $ echo "(lang dune 2.7)" > dune-project
  $ cat > dune <<'EOF'
  > (library
  >  (name lib)
  >  (modules lib)
  >  (instrumentation (backend bisect_ppx)))
  > (executables
  >  (names inproc tool)
  >  (modules inproc tool)
  >  (libraries lib bisect_ppx.runtime))
  > EOF
  $ cat > lib.ml <<'EOF'
  > let f x =
  >   if x > 0 then
  >     print_endline "positive"
  >   else
  >     print_endline "negative"
  > 
  > let g () =
  >   print_endline "g"
  > 
  > let never () =
  >   print_endline "never"
  > EOF
  $ cat > inproc.ml <<'EOF'
  > let () =
  >   Bisect.Runtime.begin_test "suite/pos";
  >   Lib.f 1;
  >   Bisect.Runtime.end_test ();
  >   Bisect.Runtime.begin_test "suite/neg";
  >   Lib.f (-1);
  >   Bisect.Runtime.end_test ();
  >   (* Same name again: merged with the first run. *)
  >   Bisect.Runtime.begin_test "suite/pos";
  >   Lib.g ();
  >   Bisect.Runtime.end_test ();
  >   (* Outside of any test: the process itself. *)
  >   Lib.g ()
  > EOF
  $ cat > tool.ml <<'EOF'
  > let () =
  >   match Sys.argv.(1) with
  >   | "pos" -> Lib.f 1
  >   | "neg" -> Lib.f (-1)
  >   | _ -> Lib.g ()
  > EOF
  $ dune build --instrument-with bisect_ppx ./inproc.exe ./tool.exe 2>&1

In-process tests. The process test is named after BISECT_TEST_NAME.

  $ mkdir inproc
  $ BISECT_FILE=inproc/bisect BISECT_TEST_NAME=inproc-main ./_build/default/inproc.exe
  positive
  negative
  g
  g
  $ bisect-ppx-report tests --coverage-path inproc
  lib.ml:2	2	suite/neg	suite/pos
  lib.ml:3	1	suite/pos
  lib.ml:5	1	suite/neg
  lib.ml:8	2	inproc-main	suite/pos
  lib.ml:11	0
  $ bisect-ppx-report tests --coverage-path inproc --list
  1	inproc-main
  2	suite/neg
  3	suite/pos

BTV-like tests: one test runs several processes, each writing its own
.coverage file under the same BISECT_TEST_NAME.

  $ mkdir -p btv/t1 btv/t2
  $ BISECT_FILE=btv/t1/bisect BISECT_TEST_NAME=btv/t1 ./_build/default/tool.exe pos
  positive
  $ BISECT_FILE=btv/t1/bisect BISECT_TEST_NAME=btv/t1 ./_build/default/tool.exe other
  g
  $ BISECT_FILE=btv/t2/bisect BISECT_TEST_NAME=btv/t2 ./_build/default/tool.exe neg
  negative
  $ BISECT_FILE=btv/t2/bisect BISECT_TEST_NAME=btv/t2 ./_build/default/tool.exe pos
  positive
  $ ls btv/t1/*.coverage | wc -l
  2
  $ bisect-ppx-report tests --coverage-path btv --file lib.ml --line 2 --line 3
  lib.ml:2	2	btv/t1	btv/t2
  lib.ml:3	2	btv/t1	btv/t2
  $ bisect-ppx-report tests --coverage-path btv --list
  3	btv/t1
  3	btv/t2

Without BISECT_TEST_NAME, a process is named after the directory of its
.coverage file.

  $ mkdir -p unnamed/a
  $ BISECT_FILE=unnamed/a/bisect ./_build/default/tool.exe neg
  negative
  $ bisect-ppx-report tests --coverage-path unnamed --line 5
  lib.ml:5	1	unnamed/a

Merging keeps the tests, and the merged file reports the same.

  $ bisect-ppx-report merge merged.coverage --coverage-path inproc --coverage-path btv --coverage-path unnamed
  $ bisect-ppx-report tests merged.coverage
  lib.ml:2	5	btv/t1	btv/t2	suite/neg	suite/pos	unnamed/a
  lib.ml:3	3	btv/t1	btv/t2	suite/pos
  lib.ml:5	3	btv/t2	suite/neg	unnamed/a
  lib.ml:8	3	btv/t1	inproc-main	suite/pos
  lib.ml:11	0
  $ bisect-ppx-report summary merged.coverage
  Coverage: 4/5 (80.00%)

Merging a merged file again is idempotent.

  $ bisect-ppx-report merge merged2.coverage merged.coverage merged.coverage
  $ bisect-ppx-report tests merged2.coverage --list
  3	btv/t1
  3	btv/t2
  1	inproc-main
  2	suite/neg
  3	suite/pos
  2	unnamed/a

Version 4 files are still read: all their visited points belong to the
directory-named process test.

  $ mkdir v4
  $ printf 'BISECT-COVERAGE-4 1 6 lib.ml 2 13 37 2 1 0' > v4/old.coverage
  $ bisect-ppx-report tests --coverage-path v4 --list
  1	v4

Many tests: the sets visited by most of them are written as bitsets, which
survive another merge.

  $ for i in $(seq 1 100); do mkdir -p many/$i; BISECT_FILE=many/$i/bisect BISECT_TEST_NAME=many/$i ./_build/default/tool.exe $( [ $((i % 10)) = 0 ] && echo neg || echo pos ) > /dev/null; done
  $ bisect-ppx-report tests --coverage-path many | cut -f 1,2
  lib.ml:2	100
  lib.ml:3	90
  lib.ml:5	10
  lib.ml:8	0
  lib.ml:11	0
  $ bisect-ppx-report tests --coverage-path many --line 5 | cut -f 3-
  many/10	many/100	many/20	many/30	many/40	many/50	many/60	many/70	many/80	many/90
  $ bisect-ppx-report merge many.coverage --coverage-path many
  $ bisect-ppx-report merge many2.coverage many.coverage merged.coverage
  $ bisect-ppx-report tests many2.coverage | cut -f 1,2
  lib.ml:2	105
  lib.ml:3	93
  lib.ml:5	13
  lib.ml:8	3
  lib.ml:11	0
  $ bisect-ppx-report tests many2.coverage --line 5 | cut -f 3-
  btv/t2	many/10	many/100	many/20	many/30	many/40	many/50	many/60	many/70	many/80	many/90	suite/neg	unnamed/a

Export by test: one line per test and source file, with the covered line
ranges.

  $ bisect-ppx-report tests merged.coverage --by-test
  btv/t1	lib.ml	2-3,8-8
  btv/t2	lib.ml	2-3,5-5
  inproc-main	lib.ml	8-8
  suite/neg	lib.ml	2-2,5-5
  suite/pos	lib.ml	2-3,8-8
  unnamed/a	lib.ml	2-2,5-5

HTML report: each covered line number carries the index of its set of tests,
and the page lists the tests of the file (as ranks in the table of all the
tests, in tests.js) and the sets (as indices into the tests of the file). Both
are written as runs of consecutive integers: for each run, its start minus the
end of the previous run, then its length minus 1. Here the page has tests 0 to
5, and the first set is [0,1,3,4,5].

With --test-links, the tests listed get links; with --strip-test-prefix, the
names shown are shorter (labels).

  $ printf 'btv/t1\thttps://example.com/t1?a=1&b=<2>\nsuite/pos\thttps://example.com/pos\n' > links.tsv
  $ bisect-ppx-report html -o html merged.coverage --test-links links.tsv --strip-test-prefix btv/ --strip-test-prefix suite/
  $ grep -o 'href="#L[0-9]*" data-tests="[0-9]*"' html/lib.ml.html
  href="#L2" data-tests="0"
  href="#L3" data-tests="1"
  href="#L5" data-tests="2"
  href="#L8" data-tests="3"
  $ grep -o '<script src="tests.js"></script>' html/lib.ml.html
  <script src="tests.js"></script>
  $ grep -o 'window.bisect_tests = .*;' html/lib.ml.html
  window.bisect_tests = {ids: [0,5], sets: [[0,1,2,2],[0,1,3,0],[1,0,2,0,2,0],[0,0,2,0,2,0]]};
  $ cat html/tests.js
  window.bisect_test_table = {names: ["btv/t1","btv/t2","inproc-main","suite/neg","suite/pos","unnamed/a"], labels: ["t1","t2","inproc-main","neg","pos","unnamed/a"], urls: ["https://example.com/t1?a=1\u0026b=\u003c2\u003e",null,null,null,"https://example.com/pos",null]};

Without per-test data (a single, unnamed test), the pages are unchanged.

  $ bisect-ppx-report html -o html-v4 --coverage-path v4 --ignore-missing-files
  $ grep -c 'data-tests\|bisect_tests\|tests.js' html-v4/lib.ml.html
  0
  [1]
  $ ls html-v4/tests.js
  ls: cannot access 'html-v4/tests.js': No such file or directory
  [2]

With BISECT_PROCESS_INFO=yes, each process also writes <file>.coverage.proc:
its pid, current directory, argv, and the command lines of its ancestors,
nearest first. The reporter ignores these files.

  $ mkdir proc
  $ BISECT_FILE=proc/bisect BISECT_PROCESS_INFO=yes sh -c './_build/default/tool.exe pos; true' launcher-marker
  positive
  $ ls proc | sed 's/[0-9][0-9]*//'
  bisect.coverage
  bisect.coverage.proc
  $ head -1 proc/*.proc
  BISECT-PROCESS-1
  $ grep -c '^pid	[0-9]*$' proc/*.proc
  1
  $ grep '^cwd	' proc/*.proc | sed "s#$PWD#PWD#"
  cwd	PWD
  $ grep '^argv	' proc/*.proc
  argv	./_build/default/tool.exe	pos
  $ grep '^parent	' proc/*.proc | head -1 | cut -f 3-
  sh	-c	./_build/default/tool.exe pos; true	launcher-marker
  $ bisect-ppx-report tests --coverage-path proc --list
  2	proc

Without it, no such file.

  $ mkdir noproc
  $ BISECT_FILE=noproc/bisect ./_build/default/tool.exe pos
  positive
  $ ls noproc | sed 's/[0-9][0-9]*//'
  bisect.coverage

merge --test-name renames every test of the inputs, e.g. to split the files
of one test into its scenarios.

  $ bisect-ppx-report merge --test-name btv/t1@scenario t1-scenario.coverage --coverage-path btv/t1
  $ bisect-ppx-report tests t1-scenario.coverage --list
  3	btv/t1@scenario
  $ bisect-ppx-report merge --test-name renamed renamed.coverage merged.coverage
  $ bisect-ppx-report tests renamed.coverage --list
  4	renamed

The covered line numbers of a page with per-test data also carry their number
of visits (largest count of the line's points, over all tests), for the panel.

  $ grep -o 'href="#L[0-9]*" data-tests="[0-9]*" data-visits="[0-9]*"' html/lib.ml.html
  href="#L2" data-tests="0" data-visits="6"
  href="#L3" data-tests="1" data-visits="3"
  href="#L5" data-tests="2" data-visits="3"
  href="#L8" data-tests="3" data-visits="3"
