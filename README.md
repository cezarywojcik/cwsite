# CezaryWojcik.com

This is a new (in construction) version of my website that is built using Node.js.
It incorporates a Jekyll-like static markdown blog engine that caches the HTML result.
It also produces an RSS feed based on the posts at `/rss`.

## Setup

You'll need Node.js 20.19 or newer. First, install dependencies:

```
npm install
```

Next, copy the example settings file:

```
cp settings.example.js settings.js
```

Then, using [your favorite editor](http://www.vim.org), edit the file and update the `authorEmail`, `port`, and `siteUrl` values. The contact form sends mail through the local `sendmail` binary unless you set `mailTransport`. If the site runs behind a reverse proxy such as nginx, also set `trustProxy` so the contact form's per-visitor rate limit sees real visitor IPs.

Next, create a `posts` folder:

```
mkdir posts
```

Create blog posts in this folder.

Posts must be named in the format `YYYY-MM-DD-some-title-here.md` as in [Jekyll](http://jekyllrb.com). Also as in Jekyll, the top of the file should have the following [YAML](http://www.yaml.org):

```
---
title: Some Title Here
layout: generic
excerpt: Some excerpt or preview from the blog post
---

Actual **Markdown** post goes here...
```

To start the site:

```
node app.js
```

To deploy it to a server, see [deploy/README.md](deploy/README.md).
