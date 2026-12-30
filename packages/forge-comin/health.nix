{
  writeShellApplication,
  curl,
  gawk,
}:
writeShellApplication {
  name = "comin-health";
  runtimeInputs = [curl gawk];
  text = ''
    curl -fsS --max-time 10 http://127.0.0.1:4243/metrics |
      awk '
        /^comin_last_fetch_failed[{]/ { fetched = 1 }
        /^comin_(last_.*_failed|is_suspended)/ && $NF != 0 { failed = 1 }
        /^comin_deployment_info[{].*status="failed"/ && $NF != 0 { failed = 1 }
        END { exit !(fetched && !failed) }'
  '';
}
