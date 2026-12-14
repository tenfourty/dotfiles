# gg-ca-dedupe.sh — source from bash or zsh (not executable on its own).
#
# GitGuardian lists its own CA twice in its shell CA bundles once macOS also trusts it (7 Dec 2026), and curl
# and git (OpenSSL) then refuse every HTTPS connection ("cert already in hash table"). This points every CA
# variable that names one of those bundles at a de-duplicated copy. Used by ~/.zshrc, ~/.zprofile and by
# vault-launched bash jobs (compass git-sync). Remove once GitGuardian fixes the duplicate.
#
# Since 10 Dec 2026 GitGuardian names the bundles shell-ca-<hash>.pem, shell-ca-node-<hash>.pem and
# shell-ca-vault-<hash>.pem (the plain shell-ca.pem still exists). Each kind gets its own fixed copy in
# ~/.cache with the hash dropped, e.g. gitguardian-shell-ca-node.pem.
__gg_ca_dedupe() {
  local v val base out done=" "
  for v in SSL_CERT_FILE CURL_CA_BUNDLE GIT_SSL_CAINFO REQUESTS_CA_BUNDLE AWS_CA_BUNDLE PIP_CERT NODE_EXTRA_CA_CERTS \
           CARGO_HTTP_CAINFO DENO_CERT GRPC_DEFAULT_SSL_ROOTS_FILE_PATH HEX_CACERTS_PATH VAULT_CACERT \
           CLOUDSDK_CORE_CUSTOM_CA_CERTS_FILE; do
    eval "val=\${$v-}"
    case "$val" in */com.gitguardian.desktop/shell-ca*.pem) ;; *) continue ;; esac
    [ -r "$val" ] || continue
    base="${val##*/}"; base="${base%.pem}"
    case "$base" in *-[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f])
      base="${base%-*}" ;; esac
    out="$HOME/.cache/gitguardian-$base.pem"
    case "$done" in *" $val "*) ;; *)
      mkdir -p "$HOME/.cache" || return 0
      awk '/BEGIN CERT/{c=""} {c=c $0 "\n"} /END CERT/{if(!s[c]++) printf "%s", c}' "$val" >"$out.tmp.$$" \
        && mv -f "$out.tmp.$$" "$out" || { rm -f "$out.tmp.$$"; continue; }
      done="$done$val " ;;
    esac
    export "$v=$out"
  done
}
__gg_ca_dedupe
unset -f __gg_ca_dedupe
