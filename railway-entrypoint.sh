#!/bin/bash
# Railway entrypoint for OpnForm: checks the variables, the volume, Postgres and Redis, does
# the steps of the image's own entrypoint, and creates the first account before nginx opens,
# so no visitor can sign up as the owner. Then s6 keeps nginx, PHP, the queue worker and the
# scheduler running. Anything that would crash-loop shows a page saying what to fix instead,
# and the deploy stays up.
set -uo pipefail
log() { echo "railway: $*"; }
notice() { stop_placeholder; exec railway-notice "$@"; }
# Values shown on the page are escaped for HTML.
esc() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }

placeholder=
stop_placeholder() {
	if [ -n "$placeholder" ]; then
		kill "$placeholder" 2>/dev/null
		wait "$placeholder" 2>/dev/null
		placeholder=
		# The placeholder must have let go of the port before the next server binds it.
		sleep 1
	fi
}
# placeholder TITLE BODY: a page that reloads itself, served while this script works.
placeholder() {
	stop_placeholder
	NOTICE_FOOTER="This page reloads itself." NOTICE_PENDING=${pending-1} railway-notice "$1" "$2<script>setTimeout(()=>location.reload(),15000)</script>" >/dev/null &
	placeholder=$!
}
# Railway stops the old container with SIGTERM, also while it is still installing.
trap 'stop_placeholder; log "stopped"; exit 0' TERM INT

app=/usr/share/nginx/html
data=$app/storage
lib=/usr/local/share/railway

case "${PORT:-}" in
'' | *[!0-9]*) export PORT=8080 ;;
esac

mem=$(cat /sys/fs/cgroup/memory.max 2>/dev/null || echo max)
floor=${OPNFORM_MEMORY_FLOOR:-450000000}
if [ "$mem" != max ] && [ "$mem" -lt "$floor" ]; then
	notice "OpnForm needs more memory" "This service may use $((mem / 1000000)) MB, and OpnForm needs at least $((floor / 1000000)) MB for its API, queue worker and scheduler. Raise the service's memory limit to 0.5 GB or more (Settings, Resource limits) and redeploy. (<code>OPNFORM_MEMORY_FLOOR</code> changes this check.)"
fi

if [ -n "${RAILWAY_ENVIRONMENT:-}" ] && [ "${VOLUME_CHECK:-true}" != false ] \
	&& ! awk -v d="$data" '$2 == d { found = 1 } END { exit !found }' /proc/self/mounts; then
	notice "Attach a volume at $data" "OpnForm keeps the files people upload in <code>$data</code>, and this service has no volume there, so they would be lost at the next redeploy. Right-click the service on the Railway canvas, choose <b>Attach volume</b>, set the mount path to <code>$data</code>, and redeploy. (<code>VOLUME_CHECK=false</code> skips this check.)"
fi

# Links in emails, form addresses and file downloads are built from APP_URL.
url=${APP_URL:-}
url=${url%/}
if ! [[ $url =~ ^https://[A-Za-z0-9.-]+\.[A-Za-z0-9-]+$ ]]; then
	notice "Fix APP_URL" "The service variable <b>APP_URL</b> (<code>$(esc "${APP_URL:-}")</code>) must be the site's public HTTPS address, like <code>https://forms.example.com</code>. The template sets it to <code>https://\${{RAILWAY_PUBLIC_DOMAIN}}</code>; for a custom domain, enter that domain instead. Set it and redeploy."
fi
export APP_URL=$url FRONT_URL=$url

# APP_KEY encrypts integration credentials and two-factor secrets, and signs file links.
if ! php $lib/check.php key APP_KEY; then
	notice "Fix APP_KEY" "The service variable <b>APP_KEY</b> is missing or isn't a Laravel key: the text <code>base64:</code> followed by 32 random bytes in base64 (44 characters). OpnForm encrypts the credentials of your integrations and two-factor secrets with it. If this site already has data, put its old key back; a new site can use one from <code>echo base64:\$(openssl rand -base64 32)</code>. Set it and redeploy."
fi
state_dir=$data/.railway
mkdir -p "$state_dir"
fingerprint=$(printf 'opnform:%s' "$APP_KEY" | sha256sum | cut -c1-32)
if [ -s "$state_dir/app-key-fingerprint" ] && [ "$(cat "$state_dir/app-key-fingerprint")" != "$fingerprint" ] \
	&& [ "${APP_KEY_CHANGED:-}" != true ]; then
	notice "APP_KEY has changed" "The service variable <b>APP_KEY</b> is not the key this site was installed with. With another key, the credentials of your integrations and two-factor sign-in can't be read any more, and file links already sent out stop working. Put the old key back and redeploy. If the change is meant, set <code>APP_KEY_CHANGED</code> to <code>true</code>, redeploy once, then remove it and connect the integrations again."
fi

for v in JWT_SECRET FRONT_API_SECRET; do
	if [ "$(printf '%s' "${!v:-}" | wc -c)" -lt 32 ]; then
		notice "Set $v" "The service variable <b>$v</b> is empty or shorter than 32 characters. JWT_SECRET signs the sign-ins, and FRONT_API_SECRET is how the Client service proves itself to the API; anyone who guesses one gets past them. The template generates both. Set a random one and redeploy (the Client service takes FRONT_API_SECRET from here, so redeploy it too)."
	fi
done
for v in DB_HOST DB_DATABASE DB_USERNAME DB_PASSWORD REDIS_HOST REDIS_PASSWORD CLIENT_HOST; do
	if [ -z "${!v:-}" ]; then
		notice "Set $v" "The service variable <b>$v</b> is empty. The template wires <code>DB_*</code> to its Postgres service (<code>\${{Postgres.POSTGRES_PASSWORD}}</code> and so on), <code>REDIS_*</code> to Redis and <code>CLIENT_HOST</code> to <code>\${{Client.RAILWAY_PRIVATE_DOMAIN}}</code>. Set it back and redeploy."
	fi
done
if ! [[ $CLIENT_HOST =~ ^[A-Za-z0-9._-]+$ ]]; then
	notice "Fix CLIENT_HOST" "The service variable <b>CLIENT_HOST</b> (<code>$(esc "$CLIENT_HOST")</code>) must be the Client service's private host name, without a scheme or port: <code>\${{Client.RAILWAY_PRIVATE_DOMAIN}}</code>. Set it back and redeploy."
fi
export DB_PORT=${DB_PORT:-5432} REDIS_PORT=${REDIS_PORT:-6379} CLIENT_PORT=${CLIENT_PORT:-3000}
for v in DB_PORT REDIS_PORT CLIENT_PORT; do
	if ! [[ ${!v} =~ ^[0-9]{1,5}$ ]]; then
		notice "Fix $v" "The service variable <b>$v</b> (<code>$(esc "${!v}")</code>) is not a port number. Leave it as the template sets it and redeploy."
	fi
done
if { [ -n "${PASSPORT_PRIVATE_KEY:-}" ] && [ -z "${PASSPORT_PUBLIC_KEY:-}" ]; } || { [ -z "${PASSPORT_PRIVATE_KEY:-}" ] && [ -n "${PASSPORT_PUBLIC_KEY:-}" ]; }; then
	notice "Set both PASSPORT keys" "Only one of <b>PASSPORT_PRIVATE_KEY</b> and <b>PASSPORT_PUBLIC_KEY</b> is set. Set both, or neither: then OpnForm keeps a generated pair on the volume. Redeploy afterwards."
fi

# Settings that are the same for every deploy; a variable of the same name wins where it says :-
export APP_ENV=production APP_DEBUG=${APP_DEBUG:-false} APP_NAME=${APP_NAME:-OpnForm} TZ=UTC
export SELF_HOSTED=true DB_CONNECTION=pgsql CACHE_DRIVER=redis QUEUE_CONNECTION=redis SESSION_DRIVER=redis
export LOG_CHANNEL=${LOG_CHANNEL:-stderr} LOG_LEVEL=${LOG_LEVEL:-warning} MAIL_MAILER=${MAIL_MAILER:-log}
# Uploaded files stay private on disk and are handed out by OpnForm only.
export FILESYSTEM_DRIVER=${FILESYSTEM_DRIVER:-local} LOCAL_FILESYSTEM_VISIBILITY=${LOCAL_FILESYSTEM_VISIBILITY:-private}
# Two calls to third parties that upstream makes unless told not to: usage statistics, and
# visitors' addresses sent to a lookup service for the country chart.
export OPNFORM_TELEMETRY_DISABLED=${OPNFORM_TELEMETRY_DISABLED:-true} IP_LOCATION_PROVIDER=${IP_LOCATION_PROVIDER:-none}
# nginx passes the visitor's address as the peer's, so no proxy header has to be trusted.
unset TRUSTED_PROXIES
if [ -z "${ADMIN_EMAILS:-}" ]; then export ADMIN_EMAILS=${ADMIN_EMAIL,,}; fi

# On a fresh deploy Postgres may still be initializing: show a page meanwhile. Credentials a
# server refuses get a page that stays until the variables are fixed.
waiting() { # waiting ROUND SERVICE HOST MESSAGE
	if [ "$1" = 1 ] || [ $(($1 % 20)) = 0 ]; then log "waiting for $2 at $3: $4"; fi
	if [ -z "$placeholder" ] && [ "$1" -ge 3 ]; then
		placeholder "Waiting for $2" "OpnForm is waiting for $2 at <code>$(esc "$3")</code> (<code>$(esc "$4")</code>). On a first deploy this takes a minute; if it lasts, check that the $2 service is running."
	fi
	# After five minutes it is no longer a slow start: the page stays up as a healthy deploy.
	if [ "$1" = 60 ]; then
		pending=
		placeholder "Waiting for $2" "OpnForm has been waiting for $2 at <code>$(esc "$3")</code> for more than five minutes (<code>$(esc "$4")</code>). Check that the $2 service is running and that this service's variables point to it. OpnForm starts by itself once it answers."
		pending=1
	fi
	if [ "$1" -lt 60 ]; then sleep 5 & else sleep 30 & fi
	wait $!
}
for i in $(seq 100000); do
	out=$(php $lib/redis.php 2>&1)
	rc=$?
	[ $rc = 0 ] && break
	if [ $rc = 2 ]; then
		notice "Redis refused the password" "Redis at <code>$(esc "$REDIS_HOST")</code> answered: <code>$(esc "$out")</code>. Check <b>REDIS_PASSWORD</b> against the Redis service's variable (the template wires it as <code>\${{Redis.REDIS_PASSWORD}}</code>), then redeploy."
	fi
	waiting "$i" Redis "$REDIS_HOST" "$out"
done
for i in $(seq 100000); do
	state=$(php $lib/db.php 2>&1)
	rc=$?
	[ $rc = 0 ] && break
	if [ $rc = 2 ]; then
		notice "The database refused the credentials" "Postgres at <code>$(esc "$DB_HOST")</code> answered: <code>$(esc "$state")</code>. Check <b>DB_USERNAME</b>, <b>DB_PASSWORD</b> and <b>DB_DATABASE</b> against the Postgres service's variables (the template wires them as <code>\${{Postgres.POSTGRES_PASSWORD}}</code> and so on), then redeploy."
	fi
	waiting "$i" Postgres "$DB_HOST" "$state"
done

if [ "$state" != installed ]; then
	# These replace the sign-up page, which would give the site to the first visitor.
	if ! php $lib/check.php email ADMIN_EMAIL; then
		notice "Fix ADMIN_EMAIL" "The service variable <b>ADMIN_EMAIL</b> (<code>$(esc "${ADMIN_EMAIL:-}")</code>) must be an email address: you sign in with it. Set it and redeploy."
	fi
	if ! php $lib/check.php password ADMIN_PASSWORD; then
		notice "Set ADMIN_PASSWORD" "The service variable <b>ADMIN_PASSWORD</b> becomes the password of your account when OpnForm installs, and OpnForm wants 8 to 72 characters with a letter, a digit and a special character. Set a long one (the template generates one) and redeploy."
	fi
	log "first boot: installing OpnForm"
fi
if [ -z "$placeholder" ]; then
	placeholder "OpnForm is starting" "OpnForm is preparing its database. This takes a few seconds."
fi

# Workers follow the plan's memory limit (Railway sets the cgroup limit to it), never the
# host's CPUs: each PHP process takes 30 to 60 MB.
[ "$mem" = max ] && mem=$((8 << 30))
if [ "$mem" -lt 900000000 ]; then
	children=3 limit=256M
elif [ "$mem" -lt 2000000000 ]; then
	children=6 limit=512M
else
	children=12 limit=1G
fi
children=${OPNFORM_PHP_WORKERS:-$children}
[[ $children =~ ^[1-9][0-9]?$ ]] || children=3
[ "$children" -lt 2 ] && children=2
cat >/usr/local/etc/php/conf.d/99-railway.ini <<INI
expose_php = Off
memory_limit = ${PHP_MEMORY_LIMIT:-$limit}
max_execution_time = ${PHP_MAX_EXECUTION_TIME:-600}
upload_max_filesize = ${PHP_UPLOAD_MAX_FILESIZE:-64M}
post_max_size = ${PHP_POST_MAX_SIZE:-64M}
INI

mkdir -p "$data/app/public" "$data/framework/cache/data" "$data/framework/sessions" "$data/framework/views" "$data/logs"
# Everything the app writes belongs to its own user; only what doesn't yet is changed.
find "$data" "$app/bootstrap/cache" ! -user www-data ! -path '*/lost+found*' -exec chown -h www-data:www-data {} +
chmod 700 "$state_dir"

# run COMMAND...: one step as the app's user, with its output kept for the page. In the
# background, so that SIGTERM is handled at once instead of after the step.
step_log=/tmp/install.log
run() {
	(cd "$app" && exec setpriv --reuid=www-data --regid=www-data --init-groups env HOME=/tmp "$@") >"$step_log" 2>&1 &
	wait $!
}
failed() { # failed WHAT
	tail -n 60 "$step_log"
	notice "$1" "The step stopped with: <code>$(esc "$(grep -v '^\s*$' "$step_log" | grep -iE 'SQLSTATE|exception|error|fail|refused' | head -n 3 | cut -c1-600)")</code>. The deploy logs have the details. Fix the cause and redeploy."
}

# The image's entrypoint, step by step.
run php artisan migrate --force || failed "The database could not be migrated"
log "database migrations: $(grep -cE ' DONE$' "$step_log") run"
run php artisan telemetry:initialize-instance || failed "OpnForm could not be initialized"
if [ -z "${PASSPORT_PRIVATE_KEY:-}${PASSPORT_PUBLIC_KEY:-}" ] && ! { [ -s "$data/oauth-private.key" ] && [ -s "$data/oauth-public.key" ]; }; then
	run php artisan passport:keys --force || failed "The MCP signing keys could not be created"
fi
run php $lib/bootstrap.php || failed "Your account could not be created"
[ -s "$step_log" ] && sed 's/^/railway: /' "$step_log"
unset ADMIN_PASSWORD
run php artisan optimize:clear && run php artisan optimize || failed "OpnForm's settings could not be read"
run php artisan app:scheduler-status --mode=record || failed "Redis could not be written to"
printf '%s\n' "$fingerprint" >"$state_dir/app-key-fingerprint"

mkdir -p /run/railway /tmp/nginx
resolvers=$(awk '$1 == "nameserver" { print ($2 ~ /:/) ? "[" $2 "]" : $2 }' /etc/resolv.conf | tr '\n' ' ')
sed -e "s/__PORT__/$PORT/g" -e "s/__WORKERS__/$((children > 6 ? 2 : 1))/" \
	-e "s/__RESOLVER__/${resolvers:-127.0.0.11}/" -e "s/__CLIENT__/$CLIENT_HOST:$CLIENT_PORT/" $lib/nginx.conf >/run/railway/nginx.conf
sed -i "s/__CHILDREN__/$children/" /usr/local/etc/php-fpm.d/zzz-railway.conf
rm -rf /run/railway/s6
cp -r $lib/s6 /run/railway/s6
# Without a provider no lookups are queued, so that worker would only take memory.
country=with
if [ "$IP_LOCATION_PROVIDER" = none ]; then
	country=without
	rm -r /run/railway/s6/country-worker
fi

stop_placeholder
log "OpnForm is up at $APP_URL with up to $children PHP workers and a queue worker, $country visitor country lookups"
exec s6-svscan /run/railway/s6
