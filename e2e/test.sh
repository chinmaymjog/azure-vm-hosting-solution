#!/usr/bin/env bash
# Runs the documented operator flow against the deployment: start Jenkins, run
# its jobs to configure the web VMs and add a PHP site, then request that site.
# shellcheck source=e2e/env.sh
. "$(dirname "$0")/env.sh"

PHP_VERSION=php8.3
SITE=e2e.example.com
JENKINS=http://localhost:8080

work="$(mktemp -d)"
jumpbox="$(jumpbox_ip)"
proxy="ssh ${SSH_OPTS[*]} -W %h:%p azureuser@$jumpbox"
mapfile -t web_ips < <(terraform -chdir="$SPOKE_DIR" output -json vm_private_ips | jq -r '.[]')
[ "${#web_ips[@]}" -gt 0 ] || die "no web VMs in the Terraform output"
lb_ip="$(tf_out "$SPOKE_DIR" lb_public_ip)"
frontdoor="$(tf_out "$SPOKE_DIR" frontdoor_url)"

log "Pointing the playbooks at this deployment"
cat > "$ROOT/infra/ansible/playbooks/var_files/database_vars.yml" <<YAML
preproduction:
  db_host: $(tf_out "$SPOKE_DIR" mysql_host)
  db_port: 3306
  db_user: dbadmin
  keyvault_name: $(tf_out "$HUB_DIR" hub_vault_name)
  keyvault_secret: mysql-admin-password
YAML

JENKINS_ADMIN_PASSWORD="$(openssl rand -hex 16)"
echo "::add-mask::$JENKINS_ADMIN_PASSWORD"
export JENKINS_ADMIN_PASSWORD
(cd "$ROOT" && make jenkins-sync && make jenkins-up)

log "Opening the SSH tunnel to Jenkins"
ssh "${SSH_OPTS[@]}" -o ExitOnForwardFailure=yes -fN -M -S "$work/tunnel" \
  -L 8080:localhost:8080 "azureuser@$jumpbox"
trap 'ssh -S "$work/tunnel" -O exit "azureuser@$jumpbox" 2>/dev/null || true; rm -rf "$work"' EXIT

printf 'user = "admin:%s"\n' "$JENKINS_ADMIN_PASSWORD" > "$work/curlrc"
jcurl() { curl -fsS -K "$work/curlrc" -b "$work/cookies" -c "$work/cookies" "$@"; }
retry 60 10 jcurl -o /dev/null "$JENKINS/api/json" || die "Jenkins did not come up"
crumb="$(jcurl "$JENKINS/crumbIssuer/api/json" | jq -r '.crumbRequestField + ":" + .crumb')"

# run_job <folder> <job> <name=value>...
run_job() {
  local url="$JENKINS/job/$1/job/$2" queue number="" result="" i param args=()
  shift 2
  for param in "$@"; do args+=(--data-urlencode "$param"); done
  log "Jenkins job ${url#"$JENKINS"/}"
  queue="$(jcurl -X POST -H "$crumb" "${args[@]}" -D - -o /dev/null "$url/buildWithParameters" |
    tr -d '\r' | awk 'tolower($1) == "location:" {print $2}')"
  [ -n "$queue" ] || die "Jenkins did not queue the job"
  for ((i = 0; i < 60; i++)); do
    number="$(jcurl "${queue%/}/api/json" | jq -r '.executable.number // empty')"
    [ -n "$number" ] && break
    sleep 5
  done
  [ -n "$number" ] || die "the job never started"
  for ((i = 0; i < 180; i++)); do
    result="$(jcurl "$url/$number/api/json" | jq -r '.result // empty')"
    [ -n "$result" ] && break
    sleep 10
  done
  # The site job prints the new database password; this log is public.
  jcurl "$url/$number/consoleText" | sed 's/Database Password:[^"]*/Database Password: [hidden]/'
  [ "$result" = "SUCCESS" ] || die "job result: ${result:-timed out}"
}

run_job Administrative_Tools configure_web_server Confirmation=true
run_job Administrative_Tools php_install "php_version=$PHP_VERSION"
run_job Hosting_Management_Portal site_add "site_url=$SITE" site_type=php "php_version=$PHP_VERSION"

# A page that logs in to MySQL with the site's own credentials from .env.
cat > "$work/probe.php" <<'PHP'
<?php
$env = [];
foreach (file(__DIR__ . '/../.env', FILE_IGNORE_NEW_LINES) as $line) {
    if ($line !== '' && $line[0] !== '#') {
        [$key, $value] = explode('=', $line, 2);
        $env[$key] = $value;
    }
}
$db = mysqli_init();
$db->ssl_set(null, null, '/etc/ssl/certs/ca-certificates.crt', null, null);
$db->real_connect($env['DB_HOST'], $env['DB_USERNAME'], $env['DB_PASSWORD'], $env['DB_DATABASE'], (int) $env['DB_PORT'], null, MYSQLI_CLIENT_SSL);
echo 'e2e-ok ', $db->query('SELECT DATABASE()')->fetch_row()[0], ' ', gethostname(), "\n";
PHP

vm() { ssh "${SSH_OPTS[@]}" -o ProxyCommand="$proxy" "azureuser@$1" "${@:2}"; }

log "Writing the probe page to the shared website storage"
# shellcheck disable=SC2016  # expands on the web VM
vm "${web_ips[0]}" 'set -e
  dir=$(sudo sed -n "s/.*\"site_user\": \"\(.*\)\",/\1/p" /backups/sites/'"$SITE"'.json)
  test -n "$dir"
  sudo tee "/websites/$dir/web/probe.php" >/dev/null
  sudo chmod 644 "/websites/$dir/web/probe.php"' < "$work/probe.php"

for ip in "${web_ips[@]}"; do
  log "Requesting the site on web VM $ip"
  vm "$ip" "curl -fsS -H 'Host: $SITE' http://localhost/probe.php" | grep e2e-ok ||
    die "PHP or MySQL failed on $ip"
done

# check_url <expected text> <curl args...>
check_url() {
  local want="$1" body
  shift
  body="$(curl -fsS --max-time 20 "$@")" && grep -q -- "$want" <<<"$body"
}

log "Requesting the site through the load balancer"
retry 30 10 check_url "e2e-ok" -H "Host: $SITE" "http://$lb_ip/probe.php" ||
  die "the load balancer does not serve the site"

log "Requesting the default page through Front Door (a new endpoint takes a while)"
default_title="$(sed -n 's:.*<title>\(.*\)</title>.*:\1:p' "$ROOT/infra/ansible/playbooks/templates/index.html" | head -n 1)"
[ -n "$default_title" ] || die "no title in the default page"
retry 60 30 check_url "$default_title" "https://$frontdoor/" || die "Front Door does not serve the default page"

log "End-to-end checks passed"
