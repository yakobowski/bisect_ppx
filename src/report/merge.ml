(* This file is part of Bisect_ppx, released under the MIT license. See
   LICENSE.md for details, or visit
   https://github.com/aantron/bisect_ppx/blob/master/LICENSE.md. *)


let output ?test_name ~to_file ~coverage_files ~coverage_paths () =
  let coverage =
    let coverage, tests =
      Input.load_coverage_with_tests ?test_name
        ~coverage_files ~coverage_paths ~expect:[] ~do_not_expect:[] ()
    in
    Bisect_common.write_coverage ~tests coverage
  in
  let () = Util.mkdirs (Filename.dirname to_file) in
  let oc = open_out to_file in
  try
    output_string oc coverage;
    close_out oc
  with exn ->
    close_out_noerr oc;
    raise exn
