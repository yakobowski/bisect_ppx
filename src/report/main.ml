(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)



(* cmdliner wrappers for each of the reports in the other .ml files, and the
   program entry point. *)



(* Helpers. *)

let workspace_dir =
  match Util.find_dune_workspace_root () with
  | None -> "./_build/default"
  | Some workspace -> Filename.concat workspace "_build/default"

let esy_source_dir =
  match Sys.getenv "cur__target_dir" with
  | exception Not_found -> []
  | directory -> [Filename.concat directory "default"]

module Arg = Cmdliner.Arg
module Cmd = Cmdliner.Cmd
module Term = Cmdliner.Term



(* Common arguments. *)

let term_info = Cmd.info ~sdocs:"COMMON OPTIONS"

let coverage_files from_position =
  Arg.(value @@ pos_right (from_position - 1) string [] @@
    info [] ~docv:"COVERAGE_FILES" ~doc:
      ("Optional list of *.coverage files produced during testing. If not " ^
      "specified, and $(b,--coverage-path) is also not specified, " ^
      "bisect-ppx-report will search for *.coverage files non-recursively " ^
      "in ./ and recursively in ./_build/, and, if run under esy, inside " ^
      "the esy sandbox. If run inside an explicit Dune workspace, ./_build/ " ^
      "is taken relative to the workspace root."))

let coverage_paths =
  Arg.(value @@ opt_all string [] @@
    info ["coverage-path"] ~docv:"DIRECTORY" ~doc:
      ("Directory in which to look for .coverage files. This option can be " ^
      "specified multiple times. The search is recursive in each directory."))

let to_file =
  Arg.(required @@ pos 0 (some string) None @@
    info [] ~docv:"OUTPUT_FILE" ~doc:"Output file name.")

let source_paths =
  Arg.(value @@ opt_all string (["."; workspace_dir] @ esy_source_dir) @@
    info ["source-path"] ~docv:"DIRECTORY" ~doc:
      ("Directory in which to look for source files. This option can be " ^
      "specified multiple times. File paths are concatenated with each " ^
      "$(b,--source-path) directory when looking for files. The default " ^
      "directories are ./ and ./_build/default/. If running inside an esy " ^
      "sandbox, the default/ directory in the sandbox is also included. If " ^
      "inside an explicit Dune workspace, ./_build/default/ is taken " ^
      "relative to the workspace root."))

let ignore_missing_files =
  Arg.(value @@ flag @@
    info ["ignore-missing-files"] ~doc:
      "Do not fail if a particular .ml or .re file can't be found.")

let service_name =
  Arg.(value @@ opt string "" @@
    info ["service-name"] ~docv:"STRING" ~doc:
      "Include \"service_name\": \"$(i,STRING)\" in the generated report.")

let service_number =
  Arg.(value @@ opt string "" @@
    info ["service-number"] ~docv:"STRING" ~doc:
      "Include \"service_number\": \"$(i,STRING)\" in the generated report.")

let service_job_id =
  Arg.(value @@ opt string "" @@
    info ["service-job-id"] ~docv:"STRING" ~doc:
      "Include \"service_job_id\": \"$(i,STRING)\" in the generated report.")

let service_pull_request =
  Arg.(value @@ opt string "" @@
    info ["service-pull-request"] ~docv:"STRING" ~doc:
      ("Include \"service_pull_request\": \"$(i,STRING)\" in the generated " ^
      "report."))

let repo_token =
  Arg.(value @@ opt string "" @@
    info ["repo-token"] ~docv:"STRING" ~doc:
      "Include \"repo_token\": \"$(i,STRING)\" in the generated report.")

let git =
  Arg.(value @@ flag @@
    info ["git"] ~doc:"Include git commit info in the generated report.")

let parallel =
  Arg.(value @@ flag @@
    info ["parallel"] ~doc:
      "Include \"parallel\": true in the generated report.")

let expect =
  Arg.(value @@ opt_all string [] @@
    info ["expect"] ~docv:"PATH" ~docs:"COMMON OPTIONS" ~doc:
      ("Check that the files at $(i,PATH) are included in the coverage " ^
      "report. This option can be given multiple times. If $(i,PATH) ends " ^
      "with a path separator (slash), it is treated as a directory name. " ^
      "The reporter scans the directory recursively, and expects all files " ^
      "in the directory to appear in the report. If $(i,PATH) does not end " ^
      "with a path separator, it is treated as the name of a single file, " ^
      "and the reporter expects that file to appear in the report. In both " ^
      "cases, files expected are limited to those with extensions .ml, " ^
      ".re, .mll, and .mly. When matching files, extensions are stripped, " ^
      "including nested .cppo extensions."))

let do_not_expect =
  Arg.(value @@ opt_all string [] @@
    info ["do-not-expect"] ~docv:"PATH" ~docs:"COMMON OPTIONS" ~doc:
      ("Excludes files from those specified with $(b,--expect). This " ^
      "option can be given multiple times. If $(i,PATH) ends with a path " ^
      "separator (slash), it is treated as a directory name. All files " ^
      "found recursively in the directory are then not required to appear " ^
      "in the report. If $(i,PATH) does not end with a path separator, it " ^
      "is treated as the name of a single file, and that file is not " ^
      "required to appear in the report."))

let verbose =
  Arg.(value @@ flag @@
    info ["verbose"] ~docs:"COMMON OPTIONS" ~doc:"Print diagnostic messages.")

let set_verbose verbose x =
  Util.verbose := verbose;
  x



(* Subcommands. *)

let html =
  let to_directory =
    Arg.(value @@ opt string "./_coverage" @@
      info ["o"] ~docv:"DIRECTORY" ~doc:"Output directory.")
  in
  let title =
    Arg.(value @@ opt string "Coverage report" @@
      info ["title"] ~docv:"STRING" ~doc:"Report title for use in HTML pages.")
  in
  let tab_size =
    Arg.(value @@ opt int 2 @@
      info ["tab-size"] ~docv:"N" ~doc:
        "Set TAB width for replacing TAB characters in HTML pages.")
  in
  let theme =
    Arg.(value @@
      opt (enum ["light", `Light; "dark", `Dark; "auto", `Auto]) `Auto @@
      info ["theme"] ~docv:"THEME" ~doc:
        ("$(i,light) or $(i,dark). The default value, $(i,auto), causes " ^
        "the report's theme to adapt to system or browser preferences."))
  in
  let tree =
    Arg.(value @@ flag @@
      info ["tree"] ~doc:
        ("Generate collapsible directory tree with per-directory summaries."))
  in
  let sort_by_stats =
    Arg.(value @@ flag @@
      info ["sort-by-stats"] ~doc:
        ("Sort files in order of increasing coverage stats."))
  in
  let test_links =
    Arg.(value @@ opt (some string) None @@
      info ["test-links"] ~docv:"FILE" ~doc:
        ("File of links for the tests listed on source pages: one line per " ^
        "test, the test name and a URL separated by a tab."))
  in
  let strip_test_prefixes =
    Arg.(value @@ opt_all string [] @@
      info ["strip-test-prefix"] ~docv:"PREFIX" ~doc:
        ("Remove this prefix from the test names shown on source pages (the " ^
        "full name stays in their tooltip). This option can be specified " ^
        "multiple times."))
  in

  let call_with_labels
      to_directory title tab_size theme coverage_files coverage_paths
      source_paths ignore_missing_files expect do_not_expect tree
      sort_by_stats test_links strip_test_prefixes =
    Html.output
      ~to_directory ~title ~tab_size ~theme ~coverage_files ~coverage_paths
      ~source_paths ~ignore_missing_files ~expect ~do_not_expect ~tree
      ~sort_by_stats ~test_links ~strip_test_prefixes
  in
  Term.(const set_verbose $ verbose $ const call_with_labels $ to_directory
    $ title $ tab_size $ theme $ coverage_files 0 $ coverage_paths
    $ source_paths $ ignore_missing_files $ expect $ do_not_expect $ tree
    $ sort_by_stats $ test_links $ strip_test_prefixes),
  term_info "html" ~doc:"Generate HTML report locally."
    ~man:[
      `S "USAGE EXAMPLE";
      `P "Run";
      `Pre "    bisect-ppx-report html";
      `P
        ("Then view the generated report at _coverage/index.html with your " ^
        "browser. All arguments are optional.")
    ]



let html_diff =
  let to_directory =
    Arg.(value @@ opt string "./_coverage" @@
      info ["o"] ~docv:"DIRECTORY" ~doc:"Output directory.")
  in
  let title =
    Arg.(value @@ opt string "Coverage diff" @@
      info ["title"] ~docv:"STRING" ~doc:"Report title for use in HTML pages.")
  in
  let tab_size =
    Arg.(value @@ opt int 2 @@
      info ["tab-size"] ~docv:"N" ~doc:
        "Set TAB width for replacing TAB characters in HTML pages.")
  in
  let theme =
    Arg.(value @@
      opt (enum ["light", `Light; "dark", `Dark; "auto", `Auto]) `Auto @@
      info ["theme"] ~docv:"THEME" ~doc:
        ("$(i,light) or $(i,dark). The default value, $(i,auto), causes " ^
        "the report's theme to adapt to system or browser preferences."))
  in
  let tree =
    Arg.(value @@ flag @@
      info ["tree"] ~doc:
        ("Generate collapsible directory tree with per-directory summaries."))
  in
  let sort_by_stats =
    Arg.(value @@ flag @@
      info ["sort-by-stats"] ~doc:
        ("Sort files in order of increasing coverage stats."))
  in
  let report1 =
    Arg.(required @@ pos 0 (some string) None @@
      info [] ~docv:"REPORT1" ~doc:"First coverage report (merged).")
  in
  let report2 =
    Arg.(required @@ pos 1 (some string) None @@
      info [] ~docv:"REPORT2" ~doc:"Second coverage report (merged).")
  in

  let call_with_labels
      to_directory title tab_size theme report1 report2
      source_paths ignore_missing_files expect do_not_expect tree
      sort_by_stats =
    Html.diff_output
      ~to_directory ~title ~tab_size ~theme ~report1 ~report2
      ~source_paths ~ignore_missing_files ~expect ~do_not_expect ~tree
      ~sort_by_stats
  in
  Term.(const set_verbose $ verbose $ const call_with_labels $ to_directory
    $ title $ tab_size $ theme $ report1 $ report2
    $ source_paths $ ignore_missing_files $ expect $ do_not_expect $ tree
    $ sort_by_stats),
  term_info "html-diff" ~doc:"Generate HTML diff report locally."
    ~man:[
      `S "USAGE EXAMPLE";
      `P "Run";
      `Pre "    bisect-ppx-report html-diff report1.coverage report2.coverage";
      `P
        ("Then view the generated report at _coverage/index.html with your " ^
        "browser.")
    ]



let send_to =
  let service =
    Arg.(required @@ pos 0
      (enum ["Codecov", Some `Codecov; "Coveralls", Some `Coveralls]) None @@
      info [] ~docv:"SERVICE" ~doc:"'Coveralls' or 'Codecov'.")
  in
  let dry_run =
    Arg.(value @@ flag @@
      info ["dry-run"] ~doc:
        ("Don't issue the final upload command and don't delete the " ^
        "intermediate coverage report file."))
  in

  let call_with_labels
      service service_name service_number service_job_id service_pull_request
      repo_token git parallel dry_run coverage_files coverage_paths source_paths
      ignore_missing_files expect do_not_expect =
    Coveralls.output_and_send
      ~service ~service_name ~service_number ~service_job_id
      ~service_pull_request ~repo_token ~git ~parallel ~dry_run ~coverage_files
      ~coverage_paths ~source_paths ~ignore_missing_files ~expect ~do_not_expect
  in
  Term.(const set_verbose $ verbose $ const call_with_labels $ service
    $ service_name $ service_number $ service_job_id $ service_pull_request
    $ repo_token $ git $ parallel $ dry_run $ coverage_files 1 $ coverage_paths
    $ source_paths $ ignore_missing_files $ expect $ do_not_expect),
  term_info "send-to" ~doc:"Send report to a supported web service."
    ~man:[`S "USAGE EXAMPLE"; `Pre "bisect-ppx-report send-to Coveralls"]



let text =
  let per_file =
    Arg.(value @@ flag @@
      info ["per-file"] ~doc:"Include coverage per source file.")
  in

  let call_with_labels
      per_file coverage_files coverage_paths expect do_not_expect =
    Text.output ~per_file ~coverage_files ~coverage_paths ~expect ~do_not_expect
  in
  Term.(const set_verbose $ verbose $ const call_with_labels
    $ per_file $ coverage_files 0 $ coverage_paths $ expect $ do_not_expect),
  term_info "summary" ~doc:"Write coverage summary to STDOUT."



let cobertura =
  let call_with_labels
      to_file coverage_files coverage_paths source_paths ignore_missing_files
      expect do_not_expect =
    Cobertura.output
      ~to_file ~coverage_files ~coverage_paths ~source_paths
      ~ignore_missing_files ~expect ~do_not_expect
  in
  Term.(const set_verbose $ verbose $ const call_with_labels $ to_file
    $ coverage_files 1 $ coverage_paths $ source_paths $ ignore_missing_files
    $ expect $ do_not_expect),
  term_info "cobertura" ~doc:"Generate Cobertura XML report"



let coveralls =
  let call_with_labels
      to_file service_name service_number service_job_id service_pull_request
      repo_token git parallel coverage_files coverage_paths source_paths
      ignore_missing_files expect do_not_expect =
    Coveralls.output
      ~to_file ~service_name ~service_number ~service_job_id
      ~service_pull_request ~repo_token ~git ~parallel ~coverage_files
      ~coverage_paths ~source_paths ~ignore_missing_files ~expect ~do_not_expect
  in
  Term.(const set_verbose $ verbose $ const call_with_labels $ to_file
    $ service_name $ service_number $ service_job_id $ service_pull_request
    $ repo_token $ git $ parallel $ coverage_files 1 $ coverage_paths
    $ source_paths $ ignore_missing_files $ expect $ do_not_expect),
  term_info "coveralls" ~doc:
    ("Generate Coveralls JSON report (for manual integration with web " ^
    "services).")



let merge =
  let test_name =
    Arg.(value @@ opt (some string) None @@
      info ["test-name"] ~docv:"NAME" ~doc:
        ("Rename every test of the input files to $(docv), merging them " ^
        "into a single test (e.g. the processes of one scenario of a test, " ^
        "whose files all carry the name of the whole test)."))
  in
  let call_with_labels test_name to_file coverage_files coverage_paths =
    Merge.output ?test_name ~to_file ~coverage_files ~coverage_paths ()
  in
  Term.(const set_verbose $ verbose $ const call_with_labels $ test_name
    $ to_file $ coverage_files 1 $ coverage_paths),
  term_info "merge" ~doc:"Merge coverage files"

let tests =
  let files =
    Arg.(value @@ opt_all string [] @@
      info ["file"] ~docv:"SOURCE_FILE" ~doc:
        ("Only report the lines of this source file, named as in the " ^
        "coverage data. This option can be specified multiple times."))
  in
  let lines =
    Arg.(value @@ opt_all int [] @@
      info ["line"] ~docv:"LINE" ~doc:
        ("Only report this line number. This option can be specified " ^
        "multiple times."))
  in
  let list =
    Arg.(value @@ flag @@
      info ["list"] ~doc:
        ("List the tests instead, with the number of points each one " ^
        "visited."))
  in
  let by_test =
    Arg.(value @@ flag @@
      info ["by-test"] ~doc:
        ("Write instead one line per source file and test that visited it: " ^
        "the test, the file, and the covered lines as ranges a-b,c-d, " ^
        "separated by tabs."))
  in
  let points =
    Arg.(value @@ flag @@
      info ["points"] ~doc:
        ("Write instead one line per point: FILE:LINE:COLUMN, its visit " ^
        "count, the number of tests that visited it and their names, " ^
        "separated by tabs."))
  in
  let call_with_labels
      files lines list by_test points coverage_files coverage_paths
      source_paths ignore_missing_files expect do_not_expect =
    Per_test.output
      ~coverage_files ~coverage_paths ~source_paths ~ignore_missing_files
      ~files ~lines ~list ~by_test ~points ~expect ~do_not_expect
  in
  Term.(const set_verbose $ verbose $ const call_with_labels $ files $ lines
    $ list $ by_test $ points $ coverage_files 0 $ coverage_paths $ source_paths
    $ ignore_missing_files $ expect $ do_not_expect),
  term_info "tests" ~doc:
    ("Write to STDOUT, for each instrumented line, the tests that visited " ^
    "it: FILE:LINE, the number of tests, and their names, separated by tabs. " ^
    "Tests are named with Bisect.Runtime.begin_test, or by the " ^
    "BISECT_TEST_NAME environment variable of the instrumented process, or " ^
    "else after the directory of the .coverage file.")

let diff =
  let output_file =
    Arg.(required @@ opt (some string) None @@
      info ["o"] ~docv:"OUTPUT_FILE" ~doc:"Output coverage file.")
  in
  let prefixes names doc =
    Arg.(value @@ opt_all string [] @@ info names ~docv:"PREFIX" ~doc)
  in
  let name_files names doc =
    Arg.(value @@ opt_all string [] @@ info names ~docv:"FILE" ~doc)
  in
  let tests =
    prefixes ["tests"]
      ("Keep the tests whose name starts with $(docv) (e.g. a test " ^
      "directory). This option can be specified multiple times. Without " ^
      "$(b,--tests) nor $(b,--tests-from), all the tests are kept.")
  in
  let tests_from =
    name_files ["tests-from"]
      "Keep the tests named in $(docv), one name per line."
  in
  let against =
    prefixes ["against"]
      ("Subtract the tests whose name starts with $(docv). This option can " ^
      "be specified multiple times. Without $(b,--against) nor " ^
      "$(b,--against-from), all the tests that are not kept are subtracted.")
  in
  let against_from =
    name_files ["against-from"]
      "Subtract the tests named in $(docv), one name per line."
  in
  let minus =
    Arg.(value @@ opt_all string [] @@
      info ["minus"] ~docv:"COVERAGE_FILE" ~doc:
        ("Also subtract every point visited in $(docv), whatever its " ^
        "tests. This option can be specified multiple times."))
  in
  let call_with_labels
      to_file tests tests_from against against_from minus_files coverage_files
      coverage_paths =
    Diff.output ~to_file
      ~keep:{prefixes = tests; name_files = tests_from}
      ~against:{prefixes = against; name_files = against_from}
      ~minus_files ~coverage_files ~coverage_paths
  in
  Term.(const set_verbose $ verbose $ const call_with_labels $ output_file
    $ tests $ tests_from $ against $ against_from $ minus $ coverage_files 0
    $ coverage_paths),
  term_info "diff" ~doc:
    ("Write the coverage of some tests minus the points visited by other " ^
    "tests: the points visited by the subtracted tests are removed, the " ^
    "other points keep their count if a kept test visited them, and get " ^
    "count 0 otherwise. The output is a coverage file for the other " ^
    "commands (html, summary, tests), but must not be merged with other " ^
    "coverage files.")
    ~man:[
      `S "USAGE EXAMPLES";
      `P "Points reached only by the tests of one directory:";
      `Pre "    bisect-ppx-report diff -o only.coverage --tests dir/ all.coverage";
      `P "Points reached by a new run and not by an old one:";
      `Pre
        "    bisect-ppx-report diff -o new.coverage --minus old.coverage \\\\\n\
        \        run/*.coverage";
    ]

(* Entry point. *)

let () =
  Cmd.group
    (term_info
      "bisect-ppx-report"
      ~doc:"Generate coverage reports for OCaml and Reason."
      ~man:[
        `S "USAGE EXAMPLE";
        `Pre
          ("bisect-ppx-report html\nbisect-ppx-report send-to Coveralls\n" ^
          "bisect-ppx-report summary");
        `P
          ("See bisect-ppx-report $(i,COMMAND) --help for further " ^
          "information on each command, including options.")
      ]
      ~exits:((Cmd.Exit.info ~doc:"on error." 1)::Cmd.Exit.defaults)
      )
    ([html; html_diff; send_to; text; cobertura; coveralls; merge; tests; diff]
    |> List.map (fun (term, info) -> Cmd.v info term))
  |> Cmd.eval
  |> exit
