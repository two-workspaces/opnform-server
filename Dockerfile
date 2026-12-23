# The official OpnForm API image (Alpine, PHP-FPM 8.3, Laravel), pinned to a release.
# The wrapper adds what Railway needs in one container, because Railway volumes can't be
# shared: nginx with OpnForm's own routes in front of PHP and the Client service, the queue
# worker, the scheduler, the first account created before the site opens, and a page that
# says what to fix instead of a crash loop. Bump client/Dockerfile together with this tag.
FROM jhumanj/opnform-api:2.9.0

RUN apk add --no-cache nginx s6 setpriv

COPY railway/ /usr/local/share/railway/
COPY --chmod=0755 railway/railway-notice railway-entrypoint.sh /usr/local/bin/

# railway-entrypoint.sh does the steps of the image's own entrypoint with their results
# checked, so the build stops when a new version changes that script: compare the two
# before bumping.
RUN set -eux; \
	echo 'e718b9472e8b73b83b9d5926531ecb33b0e065a0378431d38bb6967b71ab7e97  /usr/local/bin/opnform-entrypoint' | sha256sum -c -; \
	chmod 0755 /usr/local/share/railway/s6/*/run; \
	mv /usr/local/share/railway/php-fpm.conf /usr/local/etc/php-fpm.d/zzz-railway.conf; \
	for f in /usr/local/share/railway/*.php; do php -l "$f"; done; \
	test ! -e .env

ENTRYPOINT ["railway-entrypoint.sh"]
CMD []
