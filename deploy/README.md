# Hosting the web build on the Windows VPS

The game is a folder of static files (`index.html`, `index.wasm`, `index.pck`, …). Any web server
can host it. The build uses Godot's **no-threads** export, so it needs **no special headers**
(no COOP/COEP). It works under a sub-path such as `https://your-site/play/`.

Use **HTTPS** if you can (your bot's site probably already has it). Over plain HTTP the game still
runs, but "Add to Home Screen" (full-screen app mode on phones) won't.

## 1. Get the files onto the VPS

Every push to `main` makes GitHub Actions run the tests, export the web build and publish it to the
**`web-build`** branch (see `.github/workflows/web.yml`).

On the VPS (one-time setup: install [Git for Windows](https://git-scm.com/download/win)):

```powershell
# copy deploy\update-web.ps1 to the VPS, then:
powershell -ExecutionPolicy Bypass -File update-web.ps1 -Target C:\sites\driftlight
```

The first run asks you to sign in to GitHub (the repo is private) unless Git is already signed in.

**Auto-update (set up on the VPS):** `deploy/auto-update.ps1` is saved as
`C:\sites\update-driftlight.ps1` and runs every 15 minutes from the Task Scheduler task
**"Driftlight auto-update"**. It only downloads when there's a new build and logs updates to
`C:\sites\update-driftlight.log`. Don't use `git pull` in that folder: the build branch is
replaced on every build, so pull fails; the script uses fetch + reset instead.

No Git? Download the `driftlight-web` artifact from the latest **web-build** run on the repo's
Actions page and unzip it into the folder.

## 2. Serve the folder

Pick the one that matches what your bot's website already runs on.

### IIS
Add a **virtual directory** `play` under your existing site, pointing to `C:\sites\driftlight`
(or make a new site). The included `web.config` registers the `.wasm`/`.pck`/`.json` file types.

### Node.js / Express (common for Discord bot dashboards)
```js
const path = require('path');
app.use('/play', express.static('C:/sites/driftlight'));
```
Express already serves `.wasm` with the right type. Restart the site → `https://your-site/play/`.

### nginx (Windows build) or Caddy
```nginx
location /play/ {
    alias C:/sites/driftlight/;
    types { application/wasm wasm; }
    add_header Cache-Control no-cache;
}
```
```
# Caddyfile
your-site.example {
    handle_path /play/* {
        root * C:/sites/driftlight
        file_server
    }
}
```

**Current VPS setup (Caddy):** `C:\caddy\Caddyfile` serves the game on its own subdomain,
`https://driftlight.159.195.236.147.sslip.io/` (sslip.io resolves any name containing the IP).
A separate origin keeps the installed Driftlight app apart from the Nebulizer app (whose app
scope covers the whole main site) and gives the game its own browser storage. The old
`/play/` path redirects there. Everything else goes to the bot's site on port 8080:
```
159.195.236.147.sslip.io {
    redir /play https://driftlight.159.195.236.147.sslip.io/
    redir /play/* https://driftlight.159.195.236.147.sslip.io/
    handle {
        reverse_proxy 127.0.0.1:8080
    }
}

driftlight.159.195.236.147.sslip.io {
    @hidden path /.git /.git/*
    respond @hidden 404
    root * C:/sites/driftlight
    header Cache-Control no-cache
    file_server
}
```
Apply changes with `C:\caddy\caddy.exe reload --config C:\caddy\Caddyfile`. The previous
version is saved as `C:\caddy\Caddyfile.backup`.

### Nothing yet / just testing
```powershell
cd C:\sites\driftlight
python -m http.server 8090      # then open http://<vps-ip>:8090 (open the port in the firewall)
```

## 3. Play on the phone

Open the URL, turn the phone **sideways** (landscape), and tap **Fullscreen** on the title screen,
or use the browser's **Add to Home Screen** for a full-screen app icon.

Saves are stored **in each browser** (IndexedDB), so every friend has their own progress on their
own device. Clearing the browser's site data erases the save.

## Checking it works

- `https://your-site/play/version.txt` shows the commit the build came from.
- If you only get a spinner: open the browser dev tools console. A message like
  "incorrect response MIME type" for `index.wasm` means the server needs the `.wasm` →
  `application/wasm` type (see IIS/nginx above).
