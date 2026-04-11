---
name: speedofclick-release
description: 'End-to-end release workflow for speedofclick macOS app + widget: compile check, version bump, changelog, package dmg/zip, push to GitHub, and publish release assets with strict naming.'
argument-hint: 'Optional target version (e.g., 1.1.3) and changelog bullets'
user-invocable: true
---

# Speedofclick Release Workflow

## Outcome
Produce a complete and publishable release for speedofclick, including:
- validated source build (app + widget extension)
- updated version metadata
- release notes/changelog updates
- packaged artifacts in dist with naming conventions
- pushed git commits
- GitHub release with uploaded DMG and ZIP assets

## Use When
Use this workflow when the user asks to:
- check compile status before release
- bump version and write changelog
- package macOS deliverables (app, dmg, zip)
- push code and create GitHub release

Common trigger phrases:
- "确认有没有编译问题"
- "改版本号并写更新日志"
- "打包 app dmg zip"
- "push 到 GitHub 并发 release"

## Inputs
- Optional target version from user (e.g., `1.1.3`)
- If not provided: default to patch bump (`X.Y.Z -> X.Y.(Z+1)`)
- Changelog bullets (user-provided preferred; otherwise generated from actual changes)

## Default Decisions (No Clarification Required)
- Versioning:
1. Always update `MARKETING_VERSION` for app and widget extension.
2. Always increment `CURRENT_PROJECT_VERSION` by 1 for both targets unless user explicitly provides a build number.
- Changelog scope:
1. Update GitHub Release body.
2. Also update in-app changelog entries (including localized keys already used by the app).
- Release upload method:
1. Prefer `gh` CLI when available.
2. If `gh` is unavailable, use configured GitHub integration/API path.
- Git commit boundary:
1. Commit source/version/changelog/release metadata only.
2. Do not commit `dist` artifacts; upload them to Release assets only.

## Procedure

### 1. Preflight Compile Gate
1. Run full project build for scheme `speedofclick`.
2. Verify app target and widget extension both compile and sign.
3. If compile fails:
- stop release pipeline
- report root cause and failed file/step
- fix compile issues first, then re-run this gate

### 2. Version Decision
1. Determine release version:
- use user-specified version if given
- otherwise bump patch version by 1
2. Update version fields consistently for main app and widget extension:
- `MARKETING_VERSION`
- `CURRENT_PROJECT_VERSION` (increment by 1 by default)
3. Validate both targets share the same marketing version.

### 3. Changelog and Release Notes
1. Create/update changelog entry with heading format:
- `## <version>`
2. Ensure notes reflect real changes in this release.
3. Update in-app changelog keys (localized if project uses localized changelog entries).
4. Prepare GitHub release body format:
- `Tag & Release title: v<version>`
- body starts with `## <version>`
- bullet list of key changes

### 4. Packaging (App + Widget Safe)
1. Build archive and export release app.
2. Stage DMG contents with:
- `speedofclick.app`
- `Applications` symlink (`/Applications`)
3. Create artifacts with exact names:
- `speedofclick-macos-<version>.dmg`
- `speedofclick-macos-<version>.zip`
4. Place outputs under dist naming pattern used by repository:
- `dist/release-<version>/...`
- keep staging/archive logs consistent with existing `dist` conventions

### 5. Verification Gate
Before push/release, confirm:
- build succeeded in release path
- app launches from packaged app bundle
- widget extension is embedded in app bundle
- DMG contains `Applications` link
- ZIP contains expected app bundle
- artifact filenames exactly match convention

### 6. Git Push
1. Stage and commit only source/release metadata files.
2. Exclude non-committable generated files and local artifacts based on `.gitignore` and repo policy.
3. Push to remote branch.

### 7. GitHub Release Publish
1. Create tag `v<version>`.
2. Create release title `v<version>`.
3. Use prepared release body (`## <version>` + bullets).
4. Upload both assets:
- `speedofclick-macos-<version>.dmg`
- `speedofclick-macos-<version>.zip`
5. Prefer `gh release create` / `gh release upload` when CLI is available.
6. Verify release page shows correct assets and notes.

## Decision Points
- Compile failed? -> fix first, do not continue to versioning/release.
- User provided version? -> use it; else patch bump.
- User provided changelog? -> prefer user text; else generate from actual diff.
- Packaging mismatch? -> rebuild packaging before push/release.

## Completion Checklist
Release is complete only if all are true:
- compile gates passed (app + widget)
- version synchronized across targets
- build number (`CURRENT_PROJECT_VERSION`) incremented for both targets
- changelog and release notes updated
- in-app changelog entry updated
- DMG/ZIP generated with exact names
- assets placed in `dist/release-<version>/`
- code pushed to GitHub
- GitHub release `v<version>` published with both assets

## Failure Handling
If any step fails:
- stop at failing stage
- provide precise error and file/command context
- propose smallest safe fix
- resume pipeline from nearest verified checkpoint

## Example Prompts
- "运行 speedofclick release：先编译检查；若通过发布 1.1.3，写更新日志并上传 dmg/zip 到 GitHub Release。"
- "按 patch +1 自动发版：构建、改版本、更新 in-app changelog、打包到 dist/release-<version> 并发布。"
- "以 v1.2.0 为目标，使用我给的 release notes，完成 push + release 资产上传。"

## Related Customizations To Create Next
- A prompt `release-notes-from-git.prompt.md` to auto-draft bilingual changelog bullets from commit range.
- A hook to block commits that include `dist/**` artifacts.
- A prompt `version-bump-only.prompt.md` for safe metadata-only version updates without release publishing.
