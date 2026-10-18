# SiteViews

**Your website's total page views, in the Mac menu bar.**

<p align="center"><img src="docs/images/panel.png" width="420" alt="SiteViews in the menu bar showing 3 views, with its panel open: views, visits since the start date, last update, Refresh and Dashboard"></p>

A small menu bar app that shows one number: how many page views your site has had. Click it for visits, when it last updated, and a link to the full dashboard. It reads from [Cloudflare Web Analytics](https://www.cloudflare.com/web-analytics/), which is free, uses no cookies, and works on any site (GitHub Pages, Netlify, your own server), whether or not the domain is on Cloudflare.

**[Download](https://github.com/Mayukh-D/siteviews/releases/latest)** · macOS 14+ · Swift · no dependencies

## Why I built it

I added analytics to my portfolio, [mayukhdas.com](https://mayukhdas.com), and caught myself opening the Cloudflare dashboard every hour to see whether anyone had read a new post. I wanted the number where I'd see it anyway, without logging in to anything.

## What it does

| | |
|---|---|
| **Menu bar** | An eye and your total page views, refreshed every 10 minutes. |
| **Panel** | Total views and visits since the date you choose, last update time, Refresh, Dashboard, and Open at login. |
| **A total that keeps counting** | Cloudflare keeps about six months of data. SiteViews counts week by week and saves each finished week on your Mac, so the total keeps growing after Cloudflare drops older data. |
| **Careful setup** | It checks your token with Cloudflare before saving it, and tells you if you pasted the Web Analytics snippet instead of an API token (an easy mix-up, since both are called "token"). |

## Install

Download `SiteViews-<version>.zip` from [Releases](https://github.com/Mayukh-D/siteviews/releases/latest), unzip it, and move **SiteViews.app** to Applications.

The app is not notarized (it is ad-hoc signed, without an Apple Developer account), so the first time you open it macOS will say it can't check it. Open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway**. If you'd rather not, build it yourself (below).

## Set up

1. **Add Web Analytics to your site.** In the Cloudflare dashboard, open **Web Analytics**, add your site, and paste the script tag it gives you into your pages.
2. **Create an API token.** Go to [dash.cloudflare.com/profile/api-tokens](https://dash.cloudflare.com/profile/api-tokens), then **Create Token**, then **Create Custom Token**:
   - Permissions: **Account**, **Account Analytics**, **Read**
   - Account Resources: **Include** your account

   Copy the token (one string, about 40 characters). This is not the `token` inside the Web Analytics script tag.
3. **Find your account ID.** It's the 32-character string in your dashboard URL: `dash.cloudflare.com/<account ID>/...`
4. **Open SiteViews**, click the eye, and fill in your site, account ID, API token and the date to count from. Click **Save**.

The token is read-only. It's stored in `~/Library/Application Support/SiteViews/cloudflare-token`, readable only by your user, and sent only to Cloudflare's API.

## Build from source

```bash
git clone https://github.com/Mayukh-D/siteviews.git
cd siteviews
./build.sh
```

This compiles with `swiftc` (Xcode or the Command Line Tools), signs the app ad hoc, and installs it to `~/Applications/SiteViews.app`.

To test your setup from a terminal:

```bash
~/Applications/SiteViews.app/Contents/MacOS/SiteViews --check
```

## How it works

SiteViews queries Cloudflare's GraphQL Analytics API (`rumPageloadEventsAdaptiveGroups`) for your hostname, one week at a time from your start date, and adds the weeks up. Page views are Cloudflare's page load count; visits are page views that arrived from another site or directly. Cloudflare samples data on busy sites, so very large totals are close estimates, matching what its dashboard shows.

**Reset** in the panel removes the token and settings so you can set it up again.

## Licence

MIT
