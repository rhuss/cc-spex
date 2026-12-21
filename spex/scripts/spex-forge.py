#!/usr/bin/env python3
"""PR/MR publication, review links, and labels for the Spex workflows."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from typing import Optional, Sequence, Tuple
from urllib.error import HTTPError, URLError
from urllib.parse import quote, unquote, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener


PUBLIC_FORGES = {
    "github.com": "github",
    "gitlab.com": "gitlab",
    "gitea.com": "gitea",
    "codeberg.org": "forgejo",
}
GITEA_FORGES = ("gitea", "forgejo")


class ForgeError(Exception):
    """A command, configuration, or forge failure with a user-facing message."""


class NoRedirect(HTTPRedirectHandler):
    """Keep credentials on the configured API origin."""

    def redirect_request(self, *args, **kwargs):
        return None


def git(*args, required=False, timeout=15):
    try:
        result = subprocess.run(
            ["git", *args], capture_output=True, text=True, encoding="utf-8",
            errors="replace", timeout=timeout, env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
        )
    except subprocess.TimeoutExpired:
        if required:
            raise ForgeError(f"Git {args[0]} timed out") from None
        return ""
    if result.returncode:
        if required:
            raise ForgeError(f"Git {args[0]} failed: {result.stderr.strip()}")
        return ""
    return result.stdout.strip()


def parse_git_url(remote_url):
    """Parse Git's URL and SSH shorthand forms, leaving plain paths alone."""
    if "://" not in remote_url:
        ssh = re.fullmatch(r"(?:[^@/:]+@)?(\[[^\]]+\]|[^@/:]+):([^/].*)", remote_url)
        if not ssh or re.match(r"^[A-Za-z]:[\\/]", remote_url):
            return None
        remote_url = f"ssh://{ssh[1]}/{ssh[2]}"
    parsed = urlsplit(remote_url)
    if parsed.scheme not in ("http", "https", "ssh", "git") or not parsed.hostname:
        return None
    return parsed


def endpoint(url) -> tuple:
    """Identify the Git transport independently of the forge's web URL."""
    default_ports = {"http": 80, "https": 443, "ssh": 22, "git": 9418}
    return url.scheme, url.hostname, url.port or default_ports[url.scheme]


def repo_url(remote_url, web_root=""):
    """Return a credential-free web root and unescaped repository path."""
    parsed = parse_git_url(remote_url)
    if parsed is None:
        return "", ""
    path = unquote(parsed.path.strip("/"))
    if path.endswith(".git"):
        path = path[:-4]
    host = parsed.hostname
    authority = f"[{host}]" if ":" in host else host
    if parsed.scheme in ("http", "https") and parsed.port:
        authority += f":{parsed.port}"
    root = f"{parsed.scheme if parsed.scheme in ('http', 'https') else 'https'}://{authority}"
    if web_root:
        # HTTP remotes include a reverse proxy prefix. SSH remotes may omit it.
        prefix = unquote(urlsplit(web_root).path.strip("/"))
        if prefix and path.startswith(prefix + "/"):
            path = path[len(prefix) + 1:]
        elif prefix and parsed.scheme in ("http", "https"):
            return "", ""
        root = web_root
    if len(path.split("/")) < 2 or any(part in ("", ".", "..") for part in path.split("/")):
        return "", ""
    return root, path


class Forge:
    def __init__(self, remote=None, push_remote=None):
        remotes = git("remote", required=True).splitlines()
        preferred = next((name for name in ("upstream", "origin") if name in remotes), None)
        self.remote = remote or preferred or (remotes[0] if len(remotes) == 1 else "")
        remote_url = git("remote", "get-url", "--", self.remote)
        self.target_git_url = parse_git_url(remote_url)
        configured = git("config", "--local", "--get", "spex.forge").lower()
        web_root = git("config", "--local", "--get", "spex.forge-url").rstrip("/")
        if web_root:
            url = urlsplit(web_root)
            if url.scheme not in ("http", "https") or not url.hostname or any(
                (url.username, url.password, url.query, url.fragment)
            ):
                raise ForgeError("spex.forge-url must be an HTTP(S) web root without credentials")
        self.root, self.repo = repo_url(remote_url, web_root)
        if web_root and self.target_git_url and not self.repo:
            raise ForgeError("The target Git URL does not match the repository or instance path in spex.forge-url")
        hostname = urlsplit(self.root).hostname or ""
        self.provider = configured or PUBLIC_FORGES.get(hostname, "none")
        if self.provider not in ("github", "gitlab", "gitea", "forgejo", "none"):
            raise ForgeError(f"Unknown spex.forge value: {self.provider}")
        if not self.repo:
            self.provider = "none"
        if self.provider in ("github", *GITEA_FORGES) and len(self.repo.split("/")) != 2:
            raise ForgeError(f"Expected owner/repository for {self.provider}; check spex.forge-url")

        self.push_remote = push_remote or git("config", "--get", "remote.pushDefault")
        if not self.push_remote:
            self.push_remote = self.remote
            if self.remote == "upstream" and self.provider != "none" and "origin" in remotes:
                origin = git("remote", "get-url", "--push", "--", "origin")
                if self.source_location(origin)[0] == self.root:
                    self.push_remote = "origin"
        push_url = git("remote", "get-url", "--push", "--", self.push_remote)
        self.source_root, self.source_repo = self.source_location(push_url)
        self.branch = git("branch", "--show-current")
        self._project_ids = {}

    def source_location(self, remote_url):
        source = parse_git_url(remote_url)
        if not source or not self.root:
            return "", ""
        web = urlsplit(self.root)
        # The configured web root can use a different hostname from Git.
        if self.target_git_url and endpoint(source) == endpoint(self.target_git_url):
            return repo_url(remote_url, self.root)
        if source.scheme in ("http", "https") and endpoint(source) == endpoint(web):
            return repo_url(remote_url, self.root)
        # A forge may advertise its HTTPS and standard SSH URL interchangeably.
        if (source.scheme == "ssh" and source.hostname == web.hostname
                and source.port in (None, 22) and self.target_git_url.scheme in ("http", "https")):
            return repo_url(remote_url, self.root)
        return "", ""

    def default_branch(self):
        if not self.remote:
            return ""
        head = git("ls-remote", "--symref", "--", self.remote, "HEAD")
        for line in head.splitlines():
            if line.startswith("ref: refs/heads/") and line.endswith("\tHEAD"):
                return line[len("ref: refs/heads/"):-len("\tHEAD")]
        return ""

    def fetch_base(self, branch: str) -> str:
        """Fetch the exact target branch and pin the comparison to its commit."""
        if not self.remote or not branch:
            raise ForgeError("Specify a review target and base branch before comparing changes")
        source_ref = f"refs/heads/{branch}"
        tracking_ref = f"refs/remotes/{self.remote}/{branch}"
        git("check-ref-format", source_ref, required=True)
        git("check-ref-format", tracking_ref, required=True)
        git("fetch", "--no-tags", "--no-write-fetch-head", "--", self.remote,
            f"+{source_ref}:{tracking_ref}", required=True, timeout=None)
        return git("rev-parse", "--verify", f"{tracking_ref}^{{commit}}", required=True)

    def context(self):
        return {
            "provider": self.provider, "remote": self.remote, "push_remote": self.push_remote,
            "branch": self.branch, "default_branch": self.default_branch(),
        }

    def link(self, branch, path):
        if self.provider == "none" or not self.source_repo or not branch:
            return ""
        if self.source_root != self.root:
            return ""
        root = Path(git("rev-parse", "--show-toplevel", required=True))
        relative = Path(os.path.abspath(path)).relative_to(root).as_posix()
        route = {"github": "blob", "gitlab": "-/blob"}.get(self.provider, "src/branch")
        return f"{self.source_root}/{quote(self.source_repo)}/{route}/{quote(branch)}/{quote(relative)}"

    def token(self):
        if self.provider == "gitlab":
            return os.getenv("GITLAB_TOKEN") or os.getenv("GLAB_TOKEN")
        if self.provider == "forgejo":
            return os.getenv("FORGEJO_TOKEN") or os.getenv("GITEA_TOKEN")
        return os.getenv("GITEA_TOKEN") or os.getenv("FORGEJO_TOKEN")

    def require_https(self) -> None:
        if urlsplit(self.root).scheme != "https":
            raise ForgeError("Forge API authentication requires HTTPS. Set spex.forge-url to an HTTPS web root.")

    def request(self, method, path, payload=None):
        self.require_https()
        data = json.dumps(payload) if payload is not None else None
        if self.provider == "github":
            if not shutil.which("gh"):
                raise ForgeError("Install the gh CLI and run gh auth login for GitHub PR operations")
            cmd = ["gh", "api", "--hostname", urlsplit(self.root).hostname, "--method", method, path]
            if data is not None:
                cmd += ["--input", "-"]
            try:
                result = subprocess.run(cmd, input=data, capture_output=True, text=True,
                                        encoding="utf-8", errors="replace", timeout=30)
            except subprocess.TimeoutExpired:
                raise ForgeError(f"GitHub {method} timed out") from None
            if result.returncode:
                raise ForgeError(result.stderr.strip() or f"GitHub {method} failed")
            return json.loads(result.stdout) if result.stdout.strip() else None

        token = self.token()
        if not token:
            name = "GITLAB_TOKEN" if self.provider == "gitlab" else "GITEA_TOKEN or FORGEJO_TOKEN"
            raise ForgeError(f"Set {name} for {self.provider} PR operations")
        if self.provider == "gitlab":
            prefix, auth = "/api/v4", {"PRIVATE-TOKEN": token}
        else:
            prefix, auth = "/api/v1", {"Authorization": f"token {token}"}
        request = Request(
            self.root + prefix + path, method=method,
            data=data.encode("utf-8") if data is not None else None,
            headers={"Accept": "application/json", "Content-Type": "application/json", **auth},
        )
        try:
            with build_opener(NoRedirect()).open(request, timeout=30) as response:
                body = response.read()
        except HTTPError as error:
            raise ForgeError(f"{self.provider} {method} {path.split('?')[0]} returned HTTP {error.code}") from None
        except URLError as error:
            raise ForgeError(f"{self.provider} connection failed: {error.reason}") from None
        except TimeoutError:
            raise ForgeError(f"{self.provider} {method} timed out") from None
        return json.loads(body) if body else None

    def pages(self, path, **query):
        limit_name = "limit" if self.provider in GITEA_FORGES else "per_page"
        size = 50
        page = 1
        while True:
            params = urlencode({**query, limit_name: size, "page": page})
            rows = self.request("GET", f"{path}?{params}")
            yield from rows
            if not rows:
                return
            page += 1

    def project_id(self, repo):
        if repo not in self._project_ids:
            self._project_ids[repo] = self.request("GET", f"/projects/{quote(repo, safe='')}")["id"]
        return self._project_ids[repo]

    @property
    def repo_path(self):
        if self.provider == "gitlab":
            return f"/projects/{quote(self.repo, safe='')}"
        return f"/repos/{quote(self.repo)}"

    @property
    def pulls_path(self):
        return self.repo_path + ("/merge_requests" if self.provider == "gitlab" else "/pulls")

    def find(self, branch, base=""):
        if self.provider == "none":
            return None
        if not self.source_repo or self.source_root != self.root:
            raise ForgeError("The push and target remotes must be on the same forge for a PR")
        if self.provider == "gitlab":
            source_id = self.project_id(self.source_repo)
            query = {"state": "opened", "source_branch": branch}
            if base:
                query["target_branch"] = base
            return next((pr for pr in self.pages(self.pulls_path, **query)
                         if pr["source_project_id"] == source_id), None)
        query = {"state": "open"}
        if self.provider == "github":
            query["head"] = f"{self.source_repo.split('/')[0]}:{branch}"
            if base:
                query["base"] = base
        return next((pr for pr in self.pages(self.pulls_path, **query)
                     if pr["head"]["ref"] == branch
                     and (pr["head"].get("repo") or {}).get("full_name", "").casefold()
                     == self.source_repo.casefold()
                     and (not base or pr["base"]["ref"] == base)), None)

    def create(self, branch, base, title, body):
        if self.provider == "gitlab":
            project = quote(self.source_repo, safe="")
            fields = {"source_branch": branch, "target_branch": base, "title": title, "description": body}
            if self.source_repo != self.repo:
                fields["target_project_id"] = self.project_id(self.repo)
            return self.request("POST", f"/projects/{project}/merge_requests", fields)
        head = branch if self.source_repo == self.repo else f"{self.source_repo.split('/')[0]}:{branch}"
        fields = {"head": head, "base": base, "title": title, "body": body}
        if self.provider == "github" and self.source_repo != self.repo:
            if self.source_repo.split("/")[0].casefold() == self.repo.split("/")[0].casefold():
                fields["head_repo"] = self.source_repo.split("/")[-1]
        return self.request("POST", self.pulls_path, fields)

    def result(self, pr, action):
        return {
            "provider": self.provider, "action": action,
            "number": pr.get("iid") or pr["number"], "url": pr.get("web_url") or pr["html_url"],
        }

    def _plan_label_changes(
        self, review: dict, labels: Sequence[str], replace: Optional[Sequence[str]]
    ) -> Tuple[set, set, dict]:
        """Find the label changes the target forge can apply."""
        current_label_names = set()
        for label in review.get("labels", []):
            if isinstance(label, str):
                current_label_names.add(label)
            else:
                current_label_names.add(label["name"])

        labels_to_add = set(labels)
        labels_to_remove = set()
        if replace and replace[0] != replace[1] and replace[0] in current_label_names:
            labels_to_remove.add(replace[0])
            labels_to_add.add(replace[1])
        labels_to_add.difference_update(current_label_names)
        if not labels_to_add and not labels_to_remove:
            return labels_to_add, labels_to_remove, {}

        available_label_ids = {}
        for label in self.pages(f"{self.repo_path}/labels"):
            available_label_ids[label["name"]] = label["id"]
        for missing_label in sorted(labels_to_add - available_label_ids.keys()):
            print(
                f"WARNING: label {missing_label!r} does not exist; create it in the forge to enable it.",
                file=sys.stderr,
            )

        # Preserve the old label when the requested replacement is unavailable.
        if replace and replace[1] not in available_label_ids:
            labels_to_remove.discard(replace[0])
        labels_to_add.intersection_update(available_label_ids)
        return labels_to_add, labels_to_remove, available_label_ids

    def update(
        self,
        pr: dict,
        title: Optional[str] = None,
        body: Optional[str] = None,
        labels: Sequence[str] = (),
        replace: Optional[Sequence[str]] = (),
    ) -> dict:
        """Apply the requested review fields and label changes."""
        review_number = self.result(pr, "")["number"]
        review_path = f"{self.pulls_path}/{review_number}"
        labels_to_add, labels_to_remove, available_label_ids = self._plan_label_changes(
            pr, labels, replace
        )

        review_fields = {}
        if title is not None:
            review_fields["title"] = title
        if body is not None:
            if self.provider == "gitlab":
                review_fields["description"] = body
            else:
                review_fields["body"] = body

        # GitLab accepts field and label changes in the same request.
        if self.provider == "gitlab":
            if labels_to_add:
                review_fields["add_labels"] = ",".join(sorted(labels_to_add))
            if labels_to_remove:
                review_fields["remove_labels"] = ",".join(sorted(labels_to_remove))
            if review_fields:
                return self.request("PUT", review_path, review_fields)
            return pr

        # The other forges update labels separately from the review fields.
        if review_fields:
            pr = self.request("PATCH", review_path, review_fields)
        labels_path = f"{self.repo_path}/issues/{review_number}/labels"
        if labels_to_add:
            sorted_label_names = sorted(labels_to_add)
            if self.provider == "github":
                label_values = sorted_label_names
            else:
                label_values = []
                for label_name in sorted_label_names:
                    label_values.append(available_label_ids[label_name])
            self.request("POST", labels_path, {"labels": label_values})
        for label_name in sorted(labels_to_remove):
            if self.provider == "github":
                label_identifier = quote(label_name, safe="")
            else:
                label_identifier = available_label_ids.get(label_name)
            if label_identifier is not None:
                self.request("DELETE", f"{labels_path}/{label_identifier}")
        return pr

    def publish(self, args):
        branch = args.head or self.branch
        base = args.base or self.default_branch()
        if not branch or branch.startswith("-") or not git("show-ref", "--verify", f"refs/heads/{branch}"):
            raise ForgeError("Select an existing local feature branch before publishing")
        if not base:
            raise ForgeError("Could not detect the target's default branch; supply --base explicitly")
        if branch == base and (self.remote == self.push_remote or self.repo == self.source_repo):
            raise ForgeError("Switch off the default branch before publishing")
        if self.provider != "none" and (not self.source_repo or self.source_root != self.root):
            raise ForgeError("The push and target remotes must be on the same forge for a PR")
        if self.provider != "none":
            self.require_https()
        body = Path(args.body_file).read_text(encoding="utf-8")
        ref = f"refs/heads/{branch}"
        git("push", "-u", "--", self.push_remote, f"{ref}:{ref}", required=True, timeout=None)
        if self.provider == "none":
            print(f"Open a review request manually from {self.push_remote}:{branch} "
                  f"into {self.remote}:{base}.", file=sys.stderr)
            return {"action": "manual", "provider": self.provider, "head": branch, "base": base}

        pr = self.find(branch, base)
        action = "existing"
        if pr is None:
            pr = self.create(branch, base, args.title, body)
            action = "created"
        result = self.result(pr, action)
        if action == "existing" and args.update:
            try:
                pr = self.update(pr, args.title, body)
            except ForgeError as error:
                raise ForgeError(f"Could not update {result['url']}: {error}") from error
            result = self.result(pr, "updated")
        try:
            self.update(pr, labels=args.label, replace=args.replace_label)
        except ForgeError as error:
            print(f"WARNING: {result['url']}: {error}", file=sys.stderr)
        return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--remote", help="review target remote")
    parser.add_argument("--push-remote", help="source branch remote")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("context")
    base_ref = commands.add_parser("base-ref")
    base_ref.add_argument("--base", required=True)
    link = commands.add_parser("link")
    link.add_argument("--head")
    link.add_argument("path")
    find = commands.add_parser("find")
    find.add_argument("--head")
    find.add_argument("--base")
    publish = commands.add_parser("publish")
    publish.add_argument("--head")
    publish.add_argument("--base")
    publish.add_argument("--title", required=True)
    publish.add_argument("--body-file", required=True)
    publish.add_argument("--label", action="append", default=[])
    publish.add_argument("--replace-label", nargs=2)
    publish.add_argument("--update", action="store_true")
    edit = commands.add_parser("edit")
    edit.add_argument("--number", type=int, required=True)
    edit.add_argument("--title")
    edit.add_argument("--label", action="append", default=[])
    edit.add_argument("--replace-label", nargs=2)
    args = parser.parse_args()

    try:
        forge = Forge(args.remote, args.push_remote)
        if args.command == "context":
            result = forge.context()
        elif args.command == "base-ref":
            print(forge.fetch_base(args.base))
            return 0
        elif args.command == "link":
            print(forge.link(args.head or forge.branch, args.path))
            return 0
        elif args.command == "find":
            pr = forge.find(args.head or forge.branch, args.base)
            result = forge.result(pr, "existing") if pr else {}
        elif args.command == "edit":
            if args.title is None and not args.label and not args.replace_label:
                raise ForgeError("Supply a title or labels to edit a review request")
            if forge.provider == "none":
                raise ForgeError("Edit review requests manually for this remote")
            pr = forge.request("GET", f"{forge.pulls_path}/{args.number}")
            result = forge.result(forge.update(pr, args.title, labels=args.label, replace=args.replace_label), "updated")
        else:
            result = forge.publish(args)
        print(json.dumps(result))
        return 0
    except (ForgeError, OSError, ValueError, subprocess.TimeoutExpired) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
