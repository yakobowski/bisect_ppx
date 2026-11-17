A successful run with a complete .coverage file.

  $ echo "(lang dune 2.7)" > dune-project
  $ cat > dune <<'EOF'
  > (executable
  >  (name test)
  >  (instrumentation (backend bisect_ppx)))
  > EOF
  $ dune exec ./test.exe --instrument-with bisect_ppx
  $ mv bisect*.coverage bisect0.coverage
  $ head -c 17 bisect0.coverage; echo
  BISECT-COVERAGE-6
  $ od -An -v -tu1 -j 17 bisect0.coverage
     1   7 116 101 115 116  46 109 108   6  26  34  30 144   3  31
    33   6   1   0   1   0   0   0   1   0   1   0   0
  $ bisect-ppx-report summary --verbose
  Info: found *.coverage files in './'
  Coverage: 2/6 (33.33%)


Every strict prefix of the file is detected as truncated.

  $ size=$(wc -c < bisect0.coverage); echo $size
  46
  $ for n in $(seq 0 $((size - 1))); do
  >   head -c $n bisect0.coverage > prefix.coverage
  >   bisect-ppx-report summary prefix.coverage 2>&1
  > done | sort | uniq -c
       46 Error: coverage file 'prefix.coverage' is truncated


A version 4 file is still read, and a truncated one still detected.

  $ printf 'BISECT-COVERAGE-4 1 7 test.ml 6 13 30 45 245 229 212 6 1 0 1 0 0 0' > v4.coverage
  $ bisect-ppx-report summary v4.coverage
  Coverage: 2/6 (33.33%)
  $ printf 'BISECT-COVERAGE-4 1 7 test.m' > v4.coverage
  $ bisect-ppx-report summary v4.coverage
  Error: coverage file 'v4.coverage' is truncated
  [1]


An unknown header.

  $ printf 'BISECT-COVERAGE-3 1 0 0 0' > bad.coverage
  $ bisect-ppx-report summary bad.coverage
  Error: coverage file 'bad.coverage' has invalid file header
  [1]
