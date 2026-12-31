# rewse-blog

This repository contains the source for [blog.rewse.jp](https://blog.rewse.jp/). The site is built with Hugo and Blowfish and deployed through AWS Amplify.

## Setup

Regular development requires the following tools:

- Git
- Hugo 0.168.0 to 0.171.0

To add or modify images, also install [uv](https://docs.astral.sh/uv/) and a build of libvips with AVIF support.

After cloning the repository, initialize the Blowfish submodule:

```bash
git submodule update --init --recursive
```

Start the local server with:

```bash
hugo server
```

Use `hugo server -D` to include drafts.

## Creating a post

Store each post as a page bundle under `content/posts/<slug>/`. Use kebab-case for the slug.

```bash
hugo new posts/<slug>/index.md
```

```text
content/posts/<slug>/
├── index.md
├── featured.jpg
└── <article-images>
```

The generated `index.md` contains the following front matter:

```yaml
---
title: "Article title"
date: "2026-09-20T16:48:00+09:00"
categories:
tags:
description:
summary:
draft: true
---
```

Edit the post and its images, then preview it with `hugo server -D`. Set `draft: false` when the post is ready to publish.

## Removing image metadata

Hugo publishes the original images alongside the optimized variants, so remove their metadata before committing:

```bash
uv run scripts/strip_metadata.py --fix content/posts/<slug>/*.jpg content/posts/<slug>/*.png
```

The script keeps the Exif Copyright and Artist tags (or the PNG Copyright and Author text), an Orientation other than 1, and color profiles, and drops everything else, including camera serial numbers, XMP, and Photoshop data. It edits only metadata bytes, so the pixels are not re-encoded. Without `--fix`, it lists the files that still carry metadata; the `strip-metadata` pre-commit hook runs it in that mode. Only JPEG and PNG are supported.

## Optimizing images

After adding or modifying images, run the optimizer for that post:

```bash
uv run scripts/optimize_images.py --path content/posts/<slug>/
```

Add `--dry-run` to preview which images would be processed, or `--force` to reprocess unchanged images. The script creates resized and AVIF variants at widths of 400, 800, 1200, 1600, and 2400 pixels under `static/img/optimized/` and records their status in `.manifest.json`. Outputs wider than the source retain the source dimensions instead of being upscaled. Images with an embedded ICC profile, such as Display P3 or Adobe RGB, are converted to sRGB before the profile is stripped. The `static/img/optimized/` directory contains build artifacts and should not be committed.

## Building

Run a production-equivalent build with:

```bash
hugo --gc --minify
```

Hugo writes the generated site to `public/`. The AWS Amplify build steps and image cache are configured in `amplify.yml`.

## Monthly updates

Blowfish, Hugo, and the build image are updated together once a month rather than after each release. Each step picks the newest release that is at least 96 hours old, so a release published in the last four days waits for the next month.

1. Start the Dependabot checks for the build image. Under Insights > Dependency graph > Dependabot, open **Recent update jobs** for `Dockerfile` and for `docker/requirements.txt`, and click **Check for updates** on each. Dependabot also checks these on the first of each month, so a skipped month is picked up on the next run.
2. Update Blowfish. Read the release notes of every version between the current one and the target, then run `scripts/update_blowfish.sh`. If upstream changed any overridden layouts, the script shows the diffs and offers merge options; review the submodule and `layouts/` afterward. Without an argument, the script measures a release's age from its GitHub release date; pass a tag to choose a version yourself.
3. Update Hugo with `scripts/update_hugo.sh`. It picks a version within the range that the new Blowfish declares in `themes/blowfish/config.toml`, with no upper limit when Blowfish declares only a minimum, and writes `HUGO_VERSION` and `HUGO_SHA256` in `amplify.yml` and the Hugo range in this README. It never moves Hugo to an older version; pass a version to choose one yourself, and the script warns when it is outside the range.
4. Build the site with `scripts/run_pinned_hugo.sh --gc --minify`, and open one pull request for the Blowfish and Hugo changes. The script downloads the macOS package of the Hugo version pinned in `amplify.yml`, verifies it against the release's checksums, and runs it, so the build uses the same version as Amplify rather than the `hugo` on your `PATH`. It runs only on macOS.
5. Merge the Dependabot pull requests for the build image. Then build the image, push it under a new tag, and point Amplify's `_CUSTOM_IMAGE` at that tag. Merging the pull request alone does not change the image that Amplify uses.

## License

The contents of this repository are available under the [Creative Commons Attribution-ShareAlike 4.0 International](LICENSE) license.
