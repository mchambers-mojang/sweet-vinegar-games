#!/usr/bin/env python3
"""Monitor a Release workflow run and auto-retry iOS runner acquisition failures.

When GitHub's hosted `xcode-27` runner pool is capacity-constrained, `build-ios`
can sit queued for ~15 minutes and terminate with `conclusion: cancelled`, zero
executed steps, and the check-run annotation:
"The job was not acquired by Runner of type hosted even after multiple attempts"

This script detects that pre-execution failure and re-runs only the iOS job,
polling through multiple attempts inside a single `ubuntu-latest` watcher job so
releases can complete fire-and-forget without duplicating App Store uploads or
re-running `tag`, `build-android`, or `build-windows`.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Any, Callable, Sequence

DEFAULT_IOS_JOB_NAMES = ("build-ios / build-ios", "build-ios")
DEFAULT_MAX_ATTEMPTS = 10
DEFAULT_INITIAL_BACKOFF_SECONDS = 120
DEFAULT_BACKOFF_STEP_SECONDS = 60
DEFAULT_MAX_BACKOFF_SECONDS = 300
DEFAULT_POLL_INTERVAL_SECONDS = 30
DEFAULT_ATTEMPT_START_POLL_SECONDS = 10
DEFAULT_ATTEMPT_START_TIMEOUT_SECONDS = 180
DEFAULT_ANNOTATION_RETRIES = 3
DEFAULT_ANNOTATION_RETRY_DELAY_SECONDS = 5
DEFAULT_MAX_RUNTIME_SECONDS = 310 * 60

RUNNER_NOT_ACQUIRED_RE = re.compile(
    r"was not acquired by runner|failed to acquire.*runner|unable to acquire.*runner",
    re.IGNORECASE,
)
MANUAL_CANCEL_RE = re.compile(r"\bcancell?ed by\b", re.IGNORECASE)
REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")


class GitHubApiError(RuntimeError):
    def __init__(self, status: int, message: str, body: str = "") -> None:
        super().__init__(f"GitHub API HTTP {status}: {message}")
        self.status = status
        self.message = message
        self.body = body


@dataclass(frozen=True)
class RetryConfig:
    repo: str
    run_id: int
    max_attempts: int = DEFAULT_MAX_ATTEMPTS
    event_run_attempt: int | None = None
    inspect_attempt: int | None = None
    ios_job_names: tuple[str, ...] = DEFAULT_IOS_JOB_NAMES
    initial_backoff_seconds: int = DEFAULT_INITIAL_BACKOFF_SECONDS
    backoff_step_seconds: int = DEFAULT_BACKOFF_STEP_SECONDS
    max_backoff_seconds: int = DEFAULT_MAX_BACKOFF_SECONDS
    poll_interval_seconds: int = DEFAULT_POLL_INTERVAL_SECONDS
    attempt_start_poll_seconds: int = DEFAULT_ATTEMPT_START_POLL_SECONDS
    attempt_start_timeout_seconds: int = DEFAULT_ATTEMPT_START_TIMEOUT_SECONDS
    annotation_retries: int = DEFAULT_ANNOTATION_RETRIES
    annotation_retry_delay_seconds: int = DEFAULT_ANNOTATION_RETRY_DELAY_SECONDS
    max_runtime_seconds: int = DEFAULT_MAX_RUNTIME_SECONDS
    dry_run: bool = False


class GitHubClient:
    def __init__(
        self,
        repo: str,
        token: str,
        api_url: str = "https://api.github.com",
        sleep_fn: Callable[[float], None] = time.sleep,
        timeout_seconds: int = 30,
    ) -> None:
        if not REPO_RE.match(repo):
            raise ValueError(f"Invalid repository name: {repo!r}")
        self.repo = repo
        self.token = token
        self.api_url = api_url.rstrip("/")
        self.sleep = sleep_fn
        self.timeout_seconds = timeout_seconds

    def _request(
        self,
        method: str,
        path: str,
        payload: dict[str, Any] | None = None,
        max_transient_attempts: int = 4,
    ) -> Any:
        url = f"{self.api_url}{path}"
        data = None if payload is None else json.dumps(payload).encode("utf-8")
        headers = {
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {self.token}",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "sweet-vinegar-retry-ios-build",
        }
        if data is not None:
            headers["Content-Type"] = "application/json"

        transient_statuses = {429, 500, 502, 503, 504}
        for attempt in range(1, max_transient_attempts + 1):
            req = urllib.request.Request(url, data=data, headers=headers, method=method)
            try:
                with urllib.request.urlopen(req, timeout=self.timeout_seconds) as resp:
                    raw = resp.read().decode("utf-8").strip()
                    return json.loads(raw) if raw else {}
            except urllib.error.HTTPError as exc:
                raw_body = exc.read().decode("utf-8", errors="replace")
                message = _extract_api_message(raw_body, exc.reason)
                if exc.code in transient_statuses and attempt < max_transient_attempts:
                    delay = _retry_delay(exc.headers.get("Retry-After"), attempt)
                    _log(f"Transient HTTP {exc.code} on {method} {path}; retrying in {delay}s")
                    self.sleep(delay)
                    continue
                raise GitHubApiError(exc.code, message, raw_body) from exc
            except (urllib.error.URLError, TimeoutError) as exc:
                if attempt < max_transient_attempts:
                    delay = 5 * (2 ** (attempt - 1))
                    _log(f"Network error on {method} {path} ({exc}); retrying in {delay}s")
                    self.sleep(delay)
                    continue
                raise RuntimeError(f"Network error on {method} {path}: {exc}") from exc

        raise RuntimeError(f"Exhausted transient retries on {method} {path}")

    def get_run(self, run_id: int) -> dict[str, Any]:
        return self._request("GET", f"/repos/{self.repo}/actions/runs/{run_id}")

    def get_attempt_jobs(self, run_id: int, attempt: int) -> list[dict[str, Any]]:
        jobs: list[dict[str, Any]] = []
        page = 1
        while True:
            resp = self._request(
                "GET",
                f"/repos/{self.repo}/actions/runs/{run_id}/attempts/{attempt}/jobs?per_page=100&page={page}",
            )
            page_jobs = resp.get("jobs") or []
            jobs.extend(page_jobs)
            total_count = int(resp.get("total_count", len(jobs)))
            if not page_jobs or len(jobs) >= total_count:
                break
            page += 1
        return jobs

    def get_job_annotations(self, job_id: int) -> list[dict[str, Any]]:
        resp = self._request("GET", f"/repos/{self.repo}/check-runs/{job_id}/annotations")
        return resp if isinstance(resp, list) else []

    def rerun_job(self, job_id: int) -> dict[str, Any]:
        return self._request("POST", f"/repos/{self.repo}/actions/jobs/{job_id}/rerun", payload={})

    def rerun_failed_jobs(self, run_id: int) -> dict[str, Any]:
        return self._request("POST", f"/repos/{self.repo}/actions/runs/{run_id}/rerun-failed-jobs", payload={})


def _extract_api_message(raw_body: str, fallback: Any) -> str:
    try:
        parsed = json.loads(raw_body)
        if isinstance(parsed, dict) and parsed.get("message"):
            return str(parsed["message"])
    except json.JSONDecodeError:
        pass
    return str(fallback)


def _retry_delay(retry_after: str | None, attempt: int) -> int:
    if retry_after and retry_after.isdigit():
        return max(1, min(int(retry_after), 60))
    return 5 * (2 ** (attempt - 1))


def _log(message: str) -> None:
    print(f"[retry-ios-build] {message}", flush=True)


def compute_backoff_seconds(
    retries_triggered: int,
    initial_seconds: int = DEFAULT_INITIAL_BACKOFF_SECONDS,
    step_seconds: int = DEFAULT_BACKOFF_STEP_SECONDS,
    max_seconds: int = DEFAULT_MAX_BACKOFF_SECONDS,
) -> int:
    return min(initial_seconds + (retries_triggered * step_seconds), max_seconds)


def find_ios_job(
    jobs: Sequence[dict[str, Any]],
    ios_job_names: Sequence[str] = DEFAULT_IOS_JOB_NAMES,
) -> dict[str, Any] | None:
    expected = set(ios_job_names)
    for job in jobs:
        if job.get("name") in expected:
            return job
    return None


def is_pre_execution_candidate(job: dict[str, Any]) -> bool:
    if job.get("status") != "completed":
        return False
    if job.get("conclusion") not in ("cancelled", "failure"):
        return False
    if job.get("steps"):
        return False
    if (job.get("runner_name") or "").strip():
        return False
    return True


def classify_ios_job(
    job: dict[str, Any] | None,
    annotations: Sequence[dict[str, Any]],
) -> tuple[bool, str]:
    """Return (should_retry, reason) for the iOS job in a completed attempt."""
    if job is None:
        return False, "iOS job not found in this attempt"

    status = job.get("status")
    conclusion = job.get("conclusion")
    if status != "completed":
        return False, f"iOS job status is {status!r}, not completed"
    if conclusion == "success":
        return False, "iOS job succeeded"
    if conclusion == "skipped":
        return False, "iOS job was skipped"
    if conclusion not in ("cancelled", "failure"):
        return False, f"iOS job ended with conclusion {conclusion!r}"

    steps = job.get("steps") or []
    if steps:
        return (
            False,
            f"iOS job executed {len(steps)} step(s) on runner {job.get('runner_name')!r}; "
            "not retrying after execution started",
        )

    runner_name = (job.get("runner_name") or "").strip()
    if runner_name:
        return False, f"iOS job was assigned to runner {runner_name!r}; not retrying"

    messages = [str(a.get("message") or "") for a in annotations]
    if any(MANUAL_CANCEL_RE.search(msg) for msg in messages):
        return False, "iOS job was manually cancelled"
    if any(RUNNER_NOT_ACQUIRED_RE.search(msg) for msg in messages):
        return True, "Hosted runner was not acquired before timeout"

    return False, f"No runner-acquisition failure annotation found (annotations={messages!r})"


def _fetch_annotations_with_retry(
    client: Any,
    job_id: int,
    retries: int,
    delay_seconds: int,
    sleep_fn: Callable[[float], None],
) -> list[dict[str, Any]]:
    for attempt in range(1, max(1, retries) + 1):
        annotations = client.get_job_annotations(job_id)
        if annotations or attempt == retries:
            return annotations
        _log(f"Job {job_id} has no annotations yet; waiting {delay_seconds}s before re-checking")
        sleep_fn(delay_seconds)
    return []


def _write_summary(lines: Sequence[str], summary_path: str | None = None) -> None:
    path = summary_path if summary_path is not None else os.environ.get("GITHUB_STEP_SUMMARY")
    if not path:
        return
    with open(path, "a", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")


def _other_jobs_failed(jobs: Sequence[dict[str, Any]], ios_job_id: int) -> bool:
    for job in jobs:
        if job.get("id") == ios_job_id:
            continue
        if job.get("conclusion") not in ("success", "skipped", "neutral", None):
            return True
    return False


def monitor_and_retry(
    client: Any,
    config: RetryConfig,
    sleep_fn: Callable[[float], None] = time.sleep,
    monotonic_fn: Callable[[], float] = time.monotonic,
    summary_path: str | None = None,
) -> int:
    start_time = monotonic_fn()
    retries_triggered = 0
    min_attempt = 1
    checked_stale_event = False
    summary_lines: list[str] = [f"### Retry iOS Build (Run `{config.run_id}`)"]

    def remaining_seconds() -> float:
        return config.max_runtime_seconds - (monotonic_fn() - start_time)

    def finish(exit_code: int, outcome: str) -> int:
        summary_lines.append(f"- **Outcome:** {outcome}")
        summary_lines.append(f"- **Automatic retries triggered:** {retries_triggered}")
        _write_summary(summary_lines, summary_path=summary_path)
        return exit_code

    while True:
        run = client.get_run(config.run_id)
        live_attempt = int(run.get("run_attempt") or 1)
        status = str(run.get("status") or "")
        run_url = run.get("html_url") or ""

        if not checked_stale_event:
            checked_stale_event = True
            if run_url:
                summary_lines.append(f"- **Release run:** {run_url}")
            if (
                not config.dry_run
                and config.event_run_attempt is not None
                and live_attempt > config.event_run_attempt
                and live_attempt >= config.max_attempts
            ):
                msg = (
                    f"Run already advanced from attempt {config.event_run_attempt} to "
                    f"{live_attempt} (max_attempts={config.max_attempts}); handled by an earlier watcher."
                )
                _log(msg)
                return finish(0, msg)

        if config.dry_run and config.inspect_attempt is not None:
            attempt = config.inspect_attempt
        else:
            attempt = live_attempt
            if attempt < min_attempt or status != "completed":
                _log(
                    f"Run {config.run_id} attempt {attempt} (status={status!r}, waiting for "
                    f"attempt>={min_attempt} completed); polling"
                )
                while attempt < min_attempt or status != "completed":
                    if remaining_seconds() <= 0:
                        msg = (
                            f"Reached watcher runtime budget while attempt {attempt} is still {status!r}; "
                            "exiting without interrupting the active build."
                        )
                        _log(msg)
                        return finish(0, msg)
                    sleep_fn(min(config.poll_interval_seconds, max(1.0, remaining_seconds())))
                    run = client.get_run(config.run_id)
                    attempt = int(run.get("run_attempt") or attempt)
                    status = str(run.get("status") or "")

        jobs = client.get_attempt_jobs(config.run_id, attempt)
        ios_job = find_ios_job(jobs, config.ios_job_names)

        if ios_job is not None and ios_job.get("conclusion") == "success":
            msg = f"iOS build succeeded on attempt {attempt}."
            _log(msg)
            return finish(0, msg)

        annotations: list[dict[str, Any]] = []
        if ios_job is not None and is_pre_execution_candidate(ios_job):
            annotations = _fetch_annotations_with_retry(
                client,
                int(ios_job["id"]),
                config.annotation_retries,
                config.annotation_retry_delay_seconds,
                sleep_fn,
            )

        should_retry, reason = classify_ios_job(ios_job, annotations)
        _log(f"Attempt {attempt} evaluation: should_retry={should_retry} ({reason})")

        if not should_retry:
            return finish(0, f"Attempt {attempt}: not retrying ({reason}).")

        assert ios_job is not None
        ios_job_id = int(ios_job["id"])

        if attempt >= config.max_attempts:
            msg = (
                f"Exhausted {attempt}/{config.max_attempts} attempts waiting for a hosted "
                "xcode-27 runner."
            )
            print(f"::error::{msg}", flush=True)
            return finish(1, msg)

        backoff = compute_backoff_seconds(
            retries_triggered,
            config.initial_backoff_seconds,
            config.backoff_step_seconds,
            config.max_backoff_seconds,
        )

        if config.dry_run:
            msg = (
                f"[dry-run] Would retry job {ios_job_id} ({ios_job.get('name')}) for attempt "
                f"{attempt} -> {attempt + 1} after {backoff}s backoff."
            )
            _log(msg)
            return finish(0, msg)

        if remaining_seconds() < backoff + 60:
            msg = (
                f"Approaching watcher runtime limit ({int(remaining_seconds())}s left); "
                f"stopping before triggering attempt {attempt + 1}."
            )
            print(f"::warning::{msg}", flush=True)
            return finish(1, msg)

        _log(
            f"Waiting {backoff}s before re-running job {ios_job_id} "
            f"(attempt {attempt} -> {attempt + 1}, max={config.max_attempts})"
        )
        sleep_fn(backoff)

        # Re-check live state after backoff in case someone retried manually.
        live_run = client.get_run(config.run_id)
        if int(live_run.get("run_attempt") or attempt) > attempt or live_run.get("status") != "completed":
            _log(
                f"Run already advanced to attempt {live_run.get('run_attempt')} "
                f"(status={live_run.get('status')!r}); attaching to it."
            )
            continue

        other_failed = _other_jobs_failed(jobs, ios_job_id)
        try:
            _log(f"Requesting single-job rerun for job {ios_job_id}")
            client.rerun_job(ios_job_id)
        except GitHubApiError as err:
            if err.status in (403, 409, 422):
                check_run = client.get_run(config.run_id)
                if (
                    int(check_run.get("run_attempt") or attempt) > attempt
                    or check_run.get("status") != "completed"
                ):
                    _log(
                        f"Run already moved to attempt {check_run.get('run_attempt')} "
                        f"(status={check_run.get('status')!r}); attaching to it."
                    )
                    continue
                if not other_failed:
                    _log(
                        f"Single-job rerun returned HTTP {err.status} ({err.message}); "
                        "no other jobs failed, falling back to rerun-failed-jobs."
                    )
                    client.rerun_failed_jobs(config.run_id)
                else:
                    raise
            else:
                raise

        retries_triggered += 1
        min_attempt = attempt + 1
        summary_lines.append(f"- Retried job `{ios_job_id}` after attempt `{attempt}` ({backoff}s backoff)")

        # Wait for GitHub to register the new run attempt before polling for completion.
        wait_deadline = monotonic_fn() + config.attempt_start_timeout_seconds
        registered = False
        while monotonic_fn() < wait_deadline:
            sleep_fn(config.attempt_start_poll_seconds)
            next_run = client.get_run(config.run_id)
            next_attempt = int(next_run.get("run_attempt") or attempt)
            next_status = str(next_run.get("status") or "")
            if next_attempt >= min_attempt:
                _log(f"Observed new attempt {next_attempt} (status={next_status!r})")
                registered = True
                break

        if not registered:
            msg = (
                f"Rerun API call succeeded for attempt {attempt}, but run_attempt did not "
                f"advance within {config.attempt_start_timeout_seconds}s."
            )
            print(f"::error::{msg}", flush=True)
            return finish(1, msg)


def _parse_positive_int(value: str, name: str) -> int:
    try:
        parsed = int(value.strip())
    except ValueError as exc:
        raise ValueError(f"{name} must be an integer, got {value!r}") from exc
    if parsed <= 0:
        raise ValueError(f"{name} must be positive, got {parsed}")
    return parsed


def _parse_args(argv: Sequence[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Auto-retry Release iOS build jobs when no hosted runner is acquired."
    )
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", ""))
    parser.add_argument("--run-id", default=os.environ.get("RUN_ID", ""))
    parser.add_argument(
        "--max-attempts",
        default=os.environ.get("MAX_ATTEMPTS", str(DEFAULT_MAX_ATTEMPTS)),
    )
    parser.add_argument(
        "--event-run-attempt",
        default=os.environ.get("EVENT_RUN_ATTEMPT", ""),
    )
    parser.add_argument("--api-url", default=os.environ.get("GITHUB_API_URL", "https://api.github.com"))
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument(
        "--inspect-attempt",
        default="",
        help="With --dry-run, inspect a specific historical run attempt number.",
    )
    return parser.parse_args(argv)


def main(argv: Sequence[str] | None = None) -> int:
    args = _parse_args(argv)
    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if not token:
        print("::error::GITHUB_TOKEN is required", file=sys.stderr)
        return 1
    if not args.repo:
        print("::error::GITHUB_REPOSITORY (or --repo) is required", file=sys.stderr)
        return 1

    run_id = _parse_positive_int(args.run_id, "RUN_ID")
    max_attempts = _parse_positive_int(args.max_attempts, "MAX_ATTEMPTS")
    event_run_attempt = (
        _parse_positive_int(args.event_run_attempt, "EVENT_RUN_ATTEMPT")
        if str(args.event_run_attempt).strip()
        else None
    )
    inspect_attempt = (
        _parse_positive_int(args.inspect_attempt, "--inspect-attempt")
        if str(args.inspect_attempt).strip()
        else None
    )
    if inspect_attempt is not None and not args.dry_run:
        print("::error::--inspect-attempt may only be used with --dry-run", file=sys.stderr)
        return 1

    client = GitHubClient(repo=args.repo, token=token, api_url=args.api_url)
    config = RetryConfig(
        repo=args.repo,
        run_id=run_id,
        max_attempts=max_attempts,
        event_run_attempt=event_run_attempt,
        inspect_attempt=inspect_attempt,
        dry_run=args.dry_run,
    )
    return monitor_and_retry(client, config)


if __name__ == "__main__":
    sys.exit(main())
