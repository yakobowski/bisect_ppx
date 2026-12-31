Coverage difference: the points reached by some tests and not by others.

  $ echo "(lang dune 2.7)" > dune-project
  $ cat > dune <<'EOF2'
  > (library
  >  (name lib)
  >  (modules lib)
  >  (instrumentation (backend bisect_ppx)))
  > (executables
  >  (names inproc tool)
  >  (modules inproc tool)
  >  (libraries lib bisect_ppx.runtime))
  > EOF2
  $ cat > lib.ml <<'EOF2'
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
  > EOF2
  $ cat > inproc.ml <<'EOF2'
  > let run name f =
  >   Bisect.Runtime.begin_test name; f (); Bisect.Runtime.end_test ()
  > let () =
  >   run "a/pos" (fun () -> Lib.f 1);
  >   run "a/neg" (fun () -> Lib.f (-1));
  >   run "b/pos" (fun () -> Lib.f 1);
  >   run "b/g" Lib.g
  > EOF2
  $ cat > tool.ml <<'EOF2'
  > let () = if Sys.argv.(1) = "pos" then Lib.f 1 else Lib.g ()
  > EOF2
  $ dune build --instrument-with bisect_ppx ./inproc.exe ./tool.exe 2>&1
  $ mkdir inproc
  $ BISECT_FILE=inproc/bisect BISECT_TEST_NAME=main ./_build/default/inproc.exe
  positive
  negative
  positive
  g
  $ bisect-ppx-report tests --points --coverage-path inproc
  lib.ml:5:5	1	1	a/neg
  lib.ml:3:5	2	2	a/pos	b/pos
  lib.ml:2:3	3	3	a/neg	a/pos	b/pos
  lib.ml:8:3	1	1	b/g
  lib.ml:11:3	0	0

Points reached only by the tests of a/: the negative branch. The points visited
by other tests are removed; the never-visited point stays, uncovered.

  $ bisect-ppx-report diff -o only-a.coverage --tests a/ --coverage-path inproc
  $ bisect-ppx-report tests --points only-a.coverage
  lib.ml:5:5	1	1	a/neg
  lib.ml:11:3	0	0
  $ bisect-ppx-report tests --list only-a.coverage
  1	a/neg
  0	a/pos
  $ bisect-ppx-report summary only-a.coverage
  Coverage: 1/2 (50.00%)

Explicit subtracted tests: b/pos is neither kept nor subtracted.

  $ bisect-ppx-report diff -o a-minus-g.coverage --tests a/ --against b/g \
  >   --coverage-path inproc
  $ bisect-ppx-report tests --points a-minus-g.coverage
  lib.ml:5:5	1	1	a/neg
  lib.ml:3:5	2	1	a/pos
  lib.ml:2:3	3	2	a/neg	a/pos
  lib.ml:11:3	0	0

Test lists.

  $ printf 'a/neg\n\nb/g\n' > names
  $ bisect-ppx-report diff -o list.coverage --tests-from names \
  >   --against-from names --coverage-path inproc
  Error: test 'a/neg' is both kept and subtracted
  [1]
  $ printf 'a/neg\n' > names
  $ bisect-ppx-report diff -o list.coverage --tests-from names \
  >   --coverage-path inproc
  $ bisect-ppx-report tests --points list.coverage
  lib.ml:5:5	1	1	a/neg
  lib.ml:11:3	0	0
  $ bisect-ppx-report diff -o none.coverage --tests c/ --coverage-path inproc
  Error: no test matches the kept tests
  [1]

Difference of runs: what a new run reaches that an old one does not, with
process-level tests.

  $ mkdir old new
  $ BISECT_FILE=old/bisect ./_build/default/tool.exe pos
  positive
  $ BISECT_FILE=new/bisect ./_build/default/tool.exe pos
  positive
  $ BISECT_FILE=new/bisect ./_build/default/tool.exe g
  g
  $ bisect-ppx-report merge old.coverage --coverage-path old
  $ bisect-ppx-report diff -o gained.coverage --minus old.coverage \
  >   --coverage-path new
  $ bisect-ppx-report tests --points gained.coverage
  lib.ml:5:5	0	0
  lib.ml:8:3	1	1	new
  lib.ml:11:3	0	0

The output of diff has fewer points: merging it with other coverage is refused.

  $ bisect-ppx-report merge bad.coverage only-a.coverage old.coverage 2>&1 \
  >   | sed 's/(.*$//'
  Error: coverage file 'old.coverage' has other points than the previous files for 'lib.ml' 

The HTML report of a difference shows the remaining points only.

  $ bisect-ppx-report html -o html only-a.coverage
  $ grep -c 'data-count' html/lib.ml.html
  2
