#!/usr/bin/env bash
set -euo pipefail
phase=${1:?before or after}
[[ "$phase" == before || "$phase" == after ]]
cd "$(dirname "$0")/.."
out="evidence/$phase"
mkdir -p "$out"
base=http://127.0.0.1:8080
probe() {
  local name=$1; shift
  printf 'curl'; printf ' %q' "$@"; printf '\n'
  curl --silent --show-error --max-time 15 -i "$@" > "$out/$name.http"
  head -n 1 "$out/$name.http"
}
{
date -u --iso-8601=seconds
probe index "$base/"
probe headers -I "$base/"
probe echo-normal -G --data-urlencode 'msg=Hello' "$base/echo"
probe xss -G --data-urlencode "msg=<script>alert('XSS')</script>" "$base/echo"
probe xss-own -G --data-urlencode 'msg=<img src=x onerror=alert(8)>' "$base/echo"
probe ssti -G --data-urlencode 'msg={{7*7}}' "$base/echo"
probe search-normal -G --data-urlencode 'username=admin' "$base/search"
probe sqli -G --data-urlencode "username=admin' OR '1'='1" "$base/search"
probe sqli-false -G --data-urlencode "username=admin' AND '1'='2" "$base/search"
probe login-form "$base/login"
probe login-admin --data 'username=admin&password=admin123' "$base/login"
probe login-user --data 'username=user&password=user123' "$base/login"
probe login-sqli --data-urlencode "username=admin' -- " --data-urlencode 'password=wrong' "$base/login"
probe profile "$base/profile"
probe profile-forged -b 'user=user; role=admin' "$base/profile"
probe admin-denied "$base/admin"
probe admin-forged -b 'role=admin' "$base/admin"
probe files "$base/files/"
probe secret "$base/files/secret.txt"
probe traversal --path-as-is "$base/files/../app.py"
if [[ "$phase" == after ]]; then
  jar=$(mktemp)
  form=$(mktemp)
  trap 'rm -f "$jar" "$form"' EXIT
  for account in admin user sqli; do
    curl --silent --show-error -c "$jar" "$base/login" -o "$form"
    token=$(venv/bin/python -c 'import re,sys; print(re.search(r"name=\"csrf_token\" value=\"([^\"]+)\"", open(sys.argv[1]).read())[1])' "$form")
    username=$account
    password=${account}123
    if [[ "$account" == sqli ]]; then username="admin' -- "; password=wrong; fi
    probe "login-$account-valid-csrf" -b "$jar" -c "$jar" --data-urlencode "csrf_token=$token" --data-urlencode "username=$username" --data-urlencode "password=$password" "$base/login"
    probe "admin-as-$account" -b "$jar" "$base/admin"
    # Each login starts from a fresh cookie store.
    : > "$jar"
  done
fi
} > "$out/manual.log"
