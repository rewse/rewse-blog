# Project guidelines

## Content

- Write public content primarily in Japanese.
- Store each post as `content/posts/<kebab-case-slug>/index.md`, with `featured.jpg` and article images in the same directory.
- Use descriptive image names. Write tags in lowercase and separate multiple words with hyphens.
- Use existing category names where applicable, including `Computer`, `Photo`, `Travel`, and `What I Bought`.

## Images

Hugo publishes original images as they are, so remove their metadata with `uv run scripts/strip_metadata.py --fix <files>` before committing. It keeps only the Exif Copyright and Artist (or PNG Copyright and Author text), a non-default Orientation, and color profiles without the tags that hold a display serial number, and edits bytes without re-encoding. The `strip-metadata` pre-commit hook rejects JPEG and PNG files with any other metadata, and GIF and WebP files, which the script does not support. Run `uv run scripts/optimize_images.py` after adding or changing article images. Use `--path <post-directory>` to limit processing, `--dry-run` to inspect targets, and `--force` only when reprocessing is required. Amplify runs the script with `uv run --locked`, so after changing its inline metadata, run `XDG_CONFIG_HOME=$(mktemp -d /tmp/uvcfg.XXXXXX) uv lock --script scripts/optimize_images.py` and commit `scripts/optimize_images.py.lock`; Dependabot does not update the inline metadata or the lockfile.

## Hugo and theme

- Run `hugo` after changes that can affect rendering or configuration.
- Update Blowfish, Hugo, and the build image together once a month, not after each release, following "Monthly updates" in `README.md`.
- The Blowfish theme is a Git submodule. Before updating it, review the release notes of every version it skips; afterward, compare files under `layouts/` with their theme counterparts and run `hugo`.
- Update Hugo with `scripts/update_hugo.sh`, which keeps it within the range in `themes/blowfish/config.toml` and writes `HUGO_VERSION`, `HUGO_SHA256`, and the range in `README.md`. Check the build with `scripts/run_pinned_hugo.sh --gc --minify`, which runs the pinned version instead of the `hugo` on `PATH`.
- Use `warnf` for Hugo template debugging because minification removes HTML comments.

## AWS Amplify

- Use the default AWS CLI profile for read access and the profile `rewse-blog-deploy` for changes. That profile assumes the role `rewse-blog-deploy`, which `infra/deploy-role.yaml` defines and which has no DNS, CloudFront, or IAM write access; deploy that template as stack `rewse-blog-deploy-access` in `ap-northeast-1` with admin credentials.
- The Amplify app ID is `d8gzy6xdskncg`; the production URL is `https://blog.rewse.jp/`.
- Fetch Amplify build logs with `curl` from the signed `logUrl` returned by `aws amplify get-job`; generic web fetchers may not support the signed URL.
- In `amplify.yml`, avoid colons in unquoted echo commands and YAML multiline commands. Use relative cache paths without `${PWD}` or unnecessary wildcards.
- When changing `HUGO_VERSION` in `amplify.yml` by hand, set `HUGO_SHA256` to the `hugo_<version>_linux-amd64.tar.gz` hash from that release's `hugo_<version>_checksums.txt`; the build fails on a mismatch.
- The custom build image is `public.ecr.aws/v5r5z4u0/amplify-hugo-vips`. Amplify runs on x86_64, so build the image with `container build --platform linux/amd64` on Apple Silicon. ECR Public authentication must use `us-east-1`. Rebuild and push the image in the monthly update, after merging the Dependabot pull requests that bump a digest in `Dockerfile` or the uv version in `docker/requirements.txt`, since Amplify pulls the pushed image, not the Dockerfile. uv comes from PyPI rather than the `ghcr.io/astral-sh/uv` image because ghcr.io returns no publication date, so Dependabot cannot apply its cooldown there.

## Validation

Before pushing, run `uvx pre-commit run --all-files`, `uv run --with pyvips python -m unittest discover -s tests`, `tests/test_run_pinned_hugo.sh`, `tests/test_update_blowfish.sh`, and `tests/test_update_hugo.sh`, and commit any files the hooks reformat. Stage new files first, because `--all-files` skips untracked files. CI runs the same hooks, and `core.hooksPath` points at git-defender, so `pre-commit install` cannot run them at commit time. CI does not run the tests.
