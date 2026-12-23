# Deploy and Host OpnForm on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/opnform-server?referralCode=sLjDXb&utm_medium=integration&utm_source=button&utm_campaign=opnform-server)

[OpnForm](https://github.com/OpnForm/OpnForm) is an open-source form builder: contact forms, surveys, applications and quizzes with file uploads, conditional logic, multi-step pages and webhooks, without a limit on forms or responses. This template runs OpnForm 2.9.0 (the official images, pinned) with its own private Postgres and Redis. Your account is created before the site opens.

## About Hosting OpnForm

- **Nobody else can claim it.** On a fresh OpnForm, whoever signs up first owns the instance. Here the first account is created from the service variables before the web server starts, and sign-up stays closed: new people need an invitation.
- **Four services.** OpnForm runs the API behind nginx, the queue worker and the scheduler, and holds the uploaded files on its volume. Client renders the pages. Postgres keeps forms and responses, Redis the queue and cache. Only OpnForm has a public address; the rest is on the private network.
- **Uploads stay private.** Files that people attach are stored on your volume and only handed out through signed links that expire.
- **Real visitor addresses.** OpnForm limits sign-ins, uploads and submissions per address. Behind Railway's proxy these limits count each visitor, not the proxy, and an address made up by the sender is ignored.
- **A clear page instead of a crash loop.** If the volume is missing, a variable is unusable, `APP_KEY` has changed or the database refuses the credentials, the service shows a page that says what to fix and touches nothing.

## Common Use Cases

- Contact, booking and feedback forms embedded in your own site
- Job applications and orders with file attachments
- Surveys and quizzes with branching, scores and CSV export
- Passing responses on to Slack, Discord, Telegram, n8n or any webhook

## Dependencies for OpnForm Hosting

- PostgreSQL (included)
- Redis (included)

### Deployment Dependencies

- [OpnForm source on GitHub](https://github.com/OpnForm/OpnForm)
- [OpnForm documentation](https://docs.opnform.com)
- Official images: [opnform-api](https://hub.docker.com/r/jhumanj/opnform-api) and [opnform-client](https://hub.docker.com/r/jhumanj/opnform-client)
- [Template source on GitHub](https://github.com/two-workspaces/opnform-server)

### Implementation Details

**Sign in.** Set `ADMIN_EMAIL` to your own address when you deploy. Once the deploy has finished, open the OpnForm service's domain and sign in with that address and `ADMIN_PASSWORD` from the service's **Variables** tab. If you ever lose the password, set a new `ADMIN_PASSWORD` and redeploy: it becomes the password of the first account and signs it out everywhere.

**Two users are free.** OpnForm's free self-hosted edition is limited to two users. A third user, more than one workspace, white-label branding, custom code, audit logs and SAML need an Enterprise licence from OpnForm, entered in the app. This template changes nothing about that.

**Keep a copy of `APP_KEY`.** OpnForm encrypts the credentials of your integrations and two-factor secrets with it, and signs file links. The service refuses to start with a different key than the one it was installed with.

**Custom domain.** Add it to the OpnForm service in Railway, set `APP_URL` there to `https://your-domain`, then redeploy OpnForm and Client.

**Email.** Out of the box no email is sent; forms, responses, exports and webhooks work without it. Notifications, invitations and password resets need SMTP: set `MAIL_MAILER` to `smtp` and add `MAIL_HOST`, `MAIL_PORT`, `MAIL_USERNAME`, `MAIL_PASSWORD`, `MAIL_ENCRYPTION` and `MAIL_FROM_ADDRESS`. Railway opens outbound SMTP only on the Pro plan. To invite somebody without SMTP, set `LOG_LEVEL` to `debug`, send the invitation and copy its link from the deploy logs, then set it back.

**Privacy defaults.** Two things that OpnForm does unless told otherwise are off here: usage statistics to its makers (`OPNFORM_TELEMETRY_DISABLED`) and looking up each visitor's country at an outside service (`IP_LOCATION_PROVIDER`). Without the second, the analytics page shows countries as unknown. Pages also ask search engines not to list them, as in upstream's Docker setup; set `NUXT_PUBLIC_ENV` to `production` on the Client service to allow it.

**More settings.** Captcha keys, Google sign-in and Sheets, OpenAI, S3 storage and the rest are variables on the OpnForm service, listed in [OpnForm's documentation](https://docs.opnform.com/configuration/environment-variables). Names that start with `NUXT_` go on Client.

**Uploads.** Files up to 50 MB are accepted. Uploads that never became part of a response, and finished CSV exports, are removed from the volume after two and 31 days. `PUBLIC_UPLOADS_RATE_LIMIT_PER_HOUR` (300 per address) limits how fast a stranger can fill the volume.

**Backups.** Forms and responses are on the Postgres volume, files on the OpnForm volume. On paid plans Railway can back up both on a schedule (each service's **Backups** tab). Keep `APP_KEY` with them.

**Upgrades.** Both images move together in the template's repository, and the database migrates itself at the next start. Make a backup first.

**Memory and cost.** Every service runs within the Free plan's 0.5 GB. In a test at 0.5 GB with 16 people opening a form at once, a 20,000-response export and three 45 MB uploads at a time, OpnForm used about 75 MB of its own memory, Client 60 MB, Postgres and Redis under 20 MB each, and pages took about a second. File cache comes on top. Railway bills for the whole, about 340 MB when idle and up to 650 MB in that test, so allow about $3.50 to $6.50 a month for memory, plus CPU, volume storage and traffic.

Notes and limits:

- Keep one replica of OpnForm: its volume can only be attached to one.
- After Redis restarts, the queue worker needs up to half a minute to reconnect. Responses sent meanwhile wait in the queue.
- This is an independent community template, not made or endorsed by OpnForm. OpnForm is licensed under AGPL-3.0, except its Enterprise parts, which have their own licence; this template's wrapper files are MIT licensed.

## Why Deploy OpnForm on Railway?

Railway is a singular platform to deploy your infrastructure stack. Railway will host your infrastructure so you don't have to deal with configuration, while allowing you to vertically and horizontally scale it.

By deploying OpnForm on Railway, you are one step closer to supporting a complete full-stack application with minimal burden. Host your servers, databases, AI agents, and more on Railway.
