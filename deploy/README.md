# Deploying to a fresh droplet

These files move the site to a new Ubuntu 26.04 droplet whose SSH and HTTPS
both use post-quantum key exchange (ML-KEM hybrids).

| File | Installed as | Purpose |
| --- | --- | --- |
| `bootstrap.sh` | droplet user data | One-shot setup: users, SSH hardening, ufw, unattended-upgrades, Caddy, Node 24, postfix, the app |
| `cwsite.service` | `/etc/systemd/system/cwsite.service` | Runs `node app.js` as the `cwsite` user from `/srv/cwsite` |
| `Caddyfile` | `/etc/caddy/Caddyfile` | HTTPS for `cezarywojcik.com`, `www` redirects to it, proxies to port 3000 |
| `update.sh` | `/usr/local/bin/cwsite-update` | Pulls master, reinstalls dependencies, restarts the app, reloads Caddy |

After bootstrap you log in as `deploy` (key only, with sudo). Root login and
passwords are disabled. Only 22/tcp, 80/tcp, 443/tcp and 443/udp (HTTP/3) are
open.

## 1. Before you start

- Set `AUTHOR_EMAIL` at the top of `bootstrap.sh` to the address that should
  receive contact form messages.
- Make sure your SSH public key is added in DigitalOcean (Settings → Security
  → SSH Keys). The bootstrap copies the droplet's keys to the `deploy` user and
  only disables root login if it found one.
- At Hover (Domains → cezarywojcik.com → DNS), lower the TTL on the `@` and
  `www` A records to the minimum a day ahead, so the switch in step 5 takes
  effect quickly.

## 2. Create the droplet

Dashboard: Droplets → Create Droplet → pick the same region as the old droplet
→ Ubuntu 26.04 (LTS) x64 → the smallest Basic size is plenty → Authentication:
SSH Key (select yours) → Advanced Options → Add Initialized Data → paste the
whole edited `bootstrap.sh` → Create.

Or with `doctl` (check the image slug with
`doctl compute image list-distribution | grep 26`):

```
doctl compute droplet create cwsite --region nyc3 --size s-1vcpu-1gb \
  --image ubuntu-26-04-x64 --ssh-keys <key-fingerprint> \
  --user-data-file deploy/bootstrap.sh --wait
```

## 3. Check the new server

The bootstrap takes a few minutes. Then:

```
ssh deploy@NEW_IP
sudo cloud-init status --wait          # should end in "status: done"
ls /var/lib/cwsite-bootstrap.done
systemctl status cwsite caddy
sudo tail -50 /var/log/cloud-init-output.log   # if anything failed
```

Caddy can't get certificates until DNS points at the new IP, so preview the
app through an SSH tunnel instead:

```
ssh -L 3000:127.0.0.1:3000 deploy@NEW_IP
# then open http://localhost:3000
```

## 4. Bring over anything that isn't in git

On the old server (OpenSSH 6.6; if your key is RSA, a modern client may need
`-o PubkeyAcceptedAlgorithms=+ssh-rsa`):

- **`settings.js`** in the old app checkout. Compare it with
  `/srv/cwsite/settings.js` on the new server and copy across `authorEmail`
  and any `mailTransport`.
- **Uncommitted posts or edits.** Run `git status` in the old checkout. Commit
  anything worth keeping to master, then run `sudo cwsite-update` on the new
  server.
- **The old Caddyfile** (usually `/etc/caddy/Caddyfile`). Look for anything
  beyond the plain reverse proxy, such as other domains, redirects or headers,
  and add it to `deploy/Caddyfile`. Don't copy any `tls { curves ... }` or
  `protocols` options.
- **Contact form mail.** The form hands mail to the local postfix. New
  DigitalOcean accounts often have outbound port 25 blocked, so send yourself
  a test message from `/contact` after the switch. If it doesn't arrive
  (`sudo journalctl -u postfix@-` shows the reason), set `mailTransport` in
  `/srv/cwsite/settings.js` to an SMTP relay on port 587, then run
  `sudo systemctl restart cwsite`.

## 5. Switch DNS

At Hover, change the `@` and `www` A records to the new droplet's IP. Within a
minute or two of the change reaching Let's Encrypt, Caddy issues certificates
on its own (`journalctl -u caddy -f` shows it). Check `https://cezarywojcik.com`
and that `https://www.cezarywojcik.com` redirects there.

## 6. Verify post-quantum key exchange

SSH (needs OpenSSH 10 or newer on your machine too):

```
ssh -v deploy@cezarywojcik.com exit 2>&1 | grep "kex: algorithm"
# expect: mlkem768x25519-sha256
```

HTTPS (needs OpenSSL 3.5 or newer, e.g. `brew install openssl@3`):

```
openssl s_client -connect cezarywojcik.com:443 -groups X25519MLKEM768 </dev/null 2>/dev/null | grep -i group
# expect: Negotiated TLS1.3 group: X25519MLKEM768
```

Chrome also shows it in DevTools → Security → Connection.

## 7. Retire the old droplet

Leave the old droplet running for a few days while DNS caches expire. Then take
a final snapshot if you want one and destroy it in the DigitalOcean dashboard.
You can raise the Hover TTLs back up at the same time.

## Later deploys

```
ssh deploy@cezarywojcik.com sudo cwsite-update
```
