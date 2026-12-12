# LiveCue 2 handoff for Claude on Shane’s Mac

December 12, 2026 · [Shanetabr/LiveCue](https://github.com/Shanetabr/LiveCue)

**Next task — publish the existing website and verify it in a browser.** The public [v2 release](https://github.com/Shanetabr/LiveCue/releases/tag/v2) is already available. GitHub Pages was disabled at handoff. Daniel’s account could push code but had neither admin nor maintain access. GitHub returned HTTP 404 on the Pages creation request.

Keep hosting in this repository. Publishing requires no merge into `main`, new repository, app rebuild, tag change or payment setup. Leave Shane’s local changes intact.

## 1. Check access and the deployment branch

Use Shane’s authorized GitHub session. These read-only commands work from any directory with GitHub CLI installed. If the CLI is unavailable, use the linked GitHub pages below.

```sh
gh api user --jq .login
gh api repos/Shanetabr/LiveCue --jq '{has_pages,permissions,default_branch}'
gh api repos/Shanetabr/LiveCue/branches/gh-pages --jq .commit.sha
gh api 'repos/Shanetabr/LiveCue/contents?ref=gh-pages' --jq '.[].name'
```

Check that the account has admin or maintain access. If it lacks both, ask the repository owner to perform step 2. The [deployment branch](https://github.com/Shanetabr/LiveCue/tree/gh-pages) should contain `index.html`, `style.css`, `site.js`, `media/` and `.nojekyll` at its root. At handoff, commit `cf0f8ff` matched [the site source](https://github.com/Shanetabr/LiveCue/tree/V2_branch_ds/site) exactly.

## 2. Enable GitHub Pages

1. Open [Settings → Pages](https://github.com/Shanetabr/LiveCue/settings/pages). If Pages is already active, check its source before changing anything. If the source already matches, proceed to verification. If a different site has appeared, flag the conflict for Shane before replacing it.
2. Under **Build and deployment**, set **Source** to **Deploy from a branch**.
3. Choose **gh-pages** and **/ (root)**. Click **Save**. The HTML is at the branch root. The app’s docs directory contains Markdown guides.
4. Watch the [Actions run](https://github.com/Shanetabr/LiveCue/actions) for the Pages build and deployment. Wait for success, then use **Visit site** in Pages settings. Keep the default project URL unless Shane has already set a custom domain.

[GitHub’s publishing-source instructions](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site) cover permissions and branch selection.

## 3. Verify before reporting success

The expected project URL is **https://shanetabr.github.io/LiveCue/**. Use the URL GitHub actually reports. Preserve the project path and capitalization.

```sh
gh api repos/Shanetabr/LiveCue/pages --jq '{html_url,status,source}'
base=$(gh api repos/Shanetabr/LiveCue/pages --jq .html_url)
for asset in index.html style.css site.js media/mark.svg media/screenshot.png media/LiveCue-v2.mp4; do
  curl -fsSL -o /dev/null -w '%{http_code} %{url_effective}\n' "${base%/}/$asset" || break
done
```

- Check desktop and phone widths. Look for **Every cue. One team.**, the mint and blue waveform, and the app preview. Switch all four features and open the FAQ.
- Play **Watch demo**. Check the 60-second portrait video, sound and close behavior. Verify the app screenshots and illustrated guide load.
- Check both **Download** buttons. They should fetch [LiveCue-v2-macOS-arm64.zip](https://github.com/Shanetabr/LiveCue/releases/download/v2/LiveCue-v2-macOS-arm64.zip). Run `shasum -a 256` on the downloaded ZIP and compare with the [release notes](https://github.com/Shanetabr/LiveCue/releases/tag/v2).
- Open **Buy me a coffee**. Verify **Support Daniel** points to [Daniel’s public page](https://buymeacoffee.com/danielshaji). No transaction is needed.
- If the site returns 404, check the configured source, deployment logs, and URL path. If assets fail, compare their exact filenames and case with the deployment branch. Report the failing step and run URL if blocked.
- Return the working public URL, deployment status, and results of the checks to Shane. Only link the live website from the project README once the URL works.

## What Daniel’s branch contains

| Area | Delivered |
| --- | --- |
| Mac app | [v2 at d7c9ffb](https://github.com/Shanetabr/LiveCue/tree/v2) is version 2.0.0, build 11. The ZIP targets Apple silicon and macOS 26+. It is ad hoc signed and has no Apple notarization. |
| Operator UI | Compact vertical meters, collapsible Rules, setup in Settings, and master or standalone Pause, Resume and confirmed Clear. Clear stops capture and resets shared transcript history while retaining rules and activity. |
| Voice training | Six takes per phrase, rehearsal matching and opt-in live triggers. The input picker works while stopped or paused using separate mic capture. Initial audio no longer cancels a take. |
| Routing and sharing | Built-in two-way WING USB and RTP-MIDI bridge with a menu bar switch. One master fires cues and shares names, rules, transcript and activity with viewer Macs. |
| Documentation and media | [Operator guide](../README.md), [troubleshooting](../TROUBLESHOOTING.md), [changelog](../../CHANGELOG.md), four app images with sample data, and a [portrait ad](https://github.com/Shanetabr/LiveCue/releases/download/v2/LiveCue-v2.mp4). |
| Website | [V2_branch_ds](https://github.com/Shanetabr/LiveCue/tree/V2_branch_ds) contains the site and README updates made after the v2 tag. The church production walkthrough uses the ad’s charcoal, mint and blue palette. Downloads pin v2. The older Bridge Connector installer relies on the existing latest release. |

## Checks already run and remaining work

The app built and its extracted signature verified. Both public release assets matched the local files byte for byte. Memory, synthetic six-take training and offline sharing checks passed. Local Chrome checks covered 320, 390, 768 and 1440 pixel widths. The public Pages deployment still needs step 3.

For show readiness, rehearse on the actual talkback mic and Dante inputs, test WING traffic both ways, and verify sharing across separate Macs. Begin with visual alerts and live outputs disabled. Voice matches can be wrong. These are separate from publishing the site.

## Future site edits

Edit `site/` on `V2_branch_ds`. After reviewing and committing the intended changes, run the following from a clean, current checkout of that branch. The second command publishes the site subtree to the existing Pages branch.

```sh
git push origin V2_branch_ds
git subtree push --prefix=site origin gh-pages
```

If either push is rejected, fetch and reconcile upstream changes before retrying. Avoid force pushes. Repeat the public checks after deployment.
