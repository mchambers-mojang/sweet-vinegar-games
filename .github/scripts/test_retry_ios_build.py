#!/usr/bin/env python3
"""Unit tests for .github/scripts/retry_ios_build.py."""

from __future__ import annotations

import os
import sys
import tempfile
import unittest
from typing import Any

sys.path.insert(0, os.path.dirname(__file__))
import retry_ios_build as mod


class FakeClock:
    def __init__(self) -> None:
        self.now = 0.0
        self.sleeps: list[float] = []

    def monotonic(self) -> float:
        return self.now

    def sleep(self, seconds: float) -> None:
        self.sleeps.append(seconds)
        self.now += seconds


class FakeGitHubClient:
    def __init__(
        self,
        run_sequence: list[dict[str, Any]],
        attempt_jobs: dict[int, list[dict[str, Any]]],
        annotations: dict[int, list[list[dict[str, Any]]]] | None = None,
        rerun_job_errors: dict[int, Exception] | None = None,
    ) -> None:
        self.run_sequence = list(run_sequence)
        self.attempt_jobs = attempt_jobs
        self.annotations = annotations or {}
        self.rerun_job_errors = rerun_job_errors or {}
        self.rerun_job_calls: list[int] = []
        self.rerun_failed_calls: list[int] = []

    def get_run(self, run_id: int) -> dict[str, Any]:
        if len(self.run_sequence) > 1:
            return self.run_sequence.pop(0)
        return self.run_sequence[0]

    def get_attempt_jobs(self, run_id: int, attempt: int) -> list[dict[str, Any]]:
        return self.attempt_jobs[attempt]

    def get_job_annotations(self, job_id: int) -> list[dict[str, Any]]:
        seq = self.annotations.get(job_id, [[]])
        if len(seq) > 1:
            return seq.pop(0)
        return seq[0]

    def rerun_job(self, job_id: int) -> dict[str, Any]:
        self.rerun_job_calls.append(job_id)
        if job_id in self.rerun_job_errors:
            raise self.rerun_job_errors[job_id]
        return {}

    def rerun_failed_jobs(self, run_id: int) -> dict[str, Any]:
        self.rerun_failed_calls.append(run_id)
        return {}


def _job(
    job_id: int,
    name: str = "build-ios / build-ios",
    status: str = "completed",
    conclusion: str = "cancelled",
    runner_name: str = "",
    steps: list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    return {
        "id": job_id,
        "name": name,
        "status": status,
        "conclusion": conclusion,
        "runner_name": runner_name,
        "steps": [] if steps is None else steps,
    }


RUNNER_NOT_ACQUIRED_ANNOTATION = [
    {
        "annotation_level": "failure",
        "message": "The job was not acquired by Runner of type hosted even after multiple attempts",
    }
]


class ClassifyIosJobTests(unittest.TestCase):
    def test_retries_when_hosted_runner_not_acquired(self) -> None:
        should_retry, reason = mod.classify_ios_job(_job(101), RUNNER_NOT_ACQUIRED_ANNOTATION)
        self.assertTrue(should_retry)
        self.assertIn("not acquired", reason.lower())

    def test_does_not_retry_manual_cancel_before_steps(self) -> None:
        annotations = [{"message": "The run was canceled by @mchambers-mojang."}]
        should_retry, reason = mod.classify_ios_job(_job(102), annotations)
        self.assertFalse(should_retry)
        self.assertIn("manually cancelled", reason.lower())

    def test_does_not_retry_after_steps_started(self) -> None:
        job = _job(
            103,
            conclusion="failure",
            runner_name="GitHub Actions 1000001294",
            steps=[{"name": "Set up job", "conclusion": "success"}],
        )
        should_retry, _ = mod.classify_ios_job(job, RUNNER_NOT_ACQUIRED_ANNOTATION)
        self.assertFalse(should_retry)

    def test_does_not_retry_skipped_or_missing_job(self) -> None:
        self.assertFalse(mod.classify_ios_job(None, [])[0])
        self.assertFalse(mod.classify_ios_job(_job(104, conclusion="skipped"), [])[0])


class MonitorAndRetryTests(unittest.TestCase):
    def _config(self, **overrides: Any) -> mod.RetryConfig:
        base: dict[str, Any] = {
            "repo": "owner/repo",
            "run_id": 550,
            "max_attempts": 4,
            "initial_backoff_seconds": 120,
            "backoff_step_seconds": 60,
            "max_backoff_seconds": 300,
            "poll_interval_seconds": 30,
            "attempt_start_poll_seconds": 10,
            "attempt_start_timeout_seconds": 60,
            "annotation_retries": 3,
            "annotation_retry_delay_seconds": 5,
            "max_runtime_seconds": 310 * 60,
        }
        base.update(overrides)
        return mod.RetryConfig(**base)

    def test_multi_attempt_retry_until_ios_succeeds(self) -> None:
        clock = FakeClock()
        client = FakeGitHubClient(
            run_sequence=[
                # Attempt 1 completed -> backoff -> recheck still attempt 1
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                # Wait for attempt 2 registration -> still 1 once, then 2 queued
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                {"run_attempt": 2, "status": "queued", "conclusion": None},
                # Attempt 2 loop: queued -> in_progress -> completed
                {"run_attempt": 2, "status": "queued", "conclusion": None},
                {"run_attempt": 2, "status": "in_progress", "conclusion": None},
                {"run_attempt": 2, "status": "completed", "conclusion": "failure"},
                # Recheck after backoff -> still attempt 2
                {"run_attempt": 2, "status": "completed", "conclusion": "failure"},
                # Attempt 3 registered -> completes with success
                {"run_attempt": 3, "status": "in_progress", "conclusion": None},
                {"run_attempt": 3, "status": "completed", "conclusion": "success"},
            ],
            attempt_jobs={
                1: [_job(1, "tag", conclusion="success"), _job(11)],
                2: [_job(1, "tag", conclusion="success"), _job(22)],
                3: [_job(1, "tag", conclusion="success"), _job(33, conclusion="success", runner_name="mac-1")],
            },
            annotations={
                11: [[], RUNNER_NOT_ACQUIRED_ANNOTATION],  # simulates eventual annotation flush
                22: [RUNNER_NOT_ACQUIRED_ANNOTATION],
            },
        )

        with tempfile.TemporaryDirectory() as tmpdir:
            summary_path = os.path.join(tmpdir, "summary.md")
            rc = mod.monitor_and_retry(
                client,
                self._config(),
                sleep_fn=clock.sleep,
                monotonic_fn=clock.monotonic,
                summary_path=summary_path,
            )
            self.assertEqual(rc, 0)
            self.assertEqual(client.rerun_job_calls, [11, 22])
            self.assertEqual(client.rerun_failed_calls, [])
            self.assertIn(120, clock.sleeps)
            self.assertIn(180, clock.sleeps)
            with open(summary_path, encoding="utf-8") as fh:
                summary = fh.read()
            self.assertIn("iOS build succeeded on attempt 3", summary)

    def test_stops_with_error_when_max_attempts_reached(self) -> None:
        clock = FakeClock()
        client = FakeGitHubClient(
            run_sequence=[{"run_attempt": 4, "status": "completed", "conclusion": "failure"}],
            attempt_jobs={4: [_job(44)]},
            annotations={44: [RUNNER_NOT_ACQUIRED_ANNOTATION]},
        )

        rc = mod.monitor_and_retry(
            client,
            self._config(max_attempts=4),
            sleep_fn=clock.sleep,
            monotonic_fn=clock.monotonic,
            summary_path="",
        )
        self.assertEqual(rc, 1)
        self.assertEqual(client.rerun_job_calls, [])

    def test_stale_queued_watcher_exits_cleanly_after_prior_watcher_hit_limit(self) -> None:
        clock = FakeClock()
        client = FakeGitHubClient(
            run_sequence=[{"run_attempt": 4, "status": "completed", "conclusion": "failure"}],
            attempt_jobs={4: [_job(44)]},
            annotations={44: [RUNNER_NOT_ACQUIRED_ANNOTATION]},
        )

        rc = mod.monitor_and_retry(
            client,
            self._config(max_attempts=4, event_run_attempt=2),
            sleep_fn=clock.sleep,
            monotonic_fn=clock.monotonic,
            summary_path="",
        )
        self.assertEqual(rc, 0)
        self.assertEqual(client.rerun_job_calls, [])

    def test_attaches_if_human_reran_during_backoff(self) -> None:
        clock = FakeClock()
        client = FakeGitHubClient(
            run_sequence=[
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                # Human clicked rerun during 120s backoff:
                {"run_attempt": 2, "status": "in_progress", "conclusion": None},
                {"run_attempt": 2, "status": "completed", "conclusion": "success"},
            ],
            attempt_jobs={
                1: [_job(11)],
                2: [_job(22, conclusion="success", runner_name="mac-2")],
            },
            annotations={11: [RUNNER_NOT_ACQUIRED_ANNOTATION]},
        )

        rc = mod.monitor_and_retry(
            client,
            self._config(),
            sleep_fn=clock.sleep,
            monotonic_fn=clock.monotonic,
            summary_path="",
        )
        self.assertEqual(rc, 0)
        self.assertEqual(client.rerun_job_calls, [])

    def test_falls_back_to_rerun_failed_jobs_only_when_no_other_job_failed(self) -> None:
        clock = FakeClock()
        client = FakeGitHubClient(
            run_sequence=[
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                # Check run after 403 -> still attempt 1 completed
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                {"run_attempt": 2, "status": "completed", "conclusion": "success"},
            ],
            attempt_jobs={
                1: [_job(1, "tag", conclusion="success"), _job(11)],
                2: [_job(1, "tag", conclusion="success"), _job(22, conclusion="success", runner_name="mac-3")],
            },
            annotations={11: [RUNNER_NOT_ACQUIRED_ANNOTATION]},
            rerun_job_errors={11: mod.GitHubApiError(403, "Cannot rerun reusable job directly")},
        )

        rc = mod.monitor_and_retry(
            client,
            self._config(),
            sleep_fn=clock.sleep,
            monotonic_fn=clock.monotonic,
            summary_path="",
        )
        self.assertEqual(rc, 0)
        self.assertEqual(client.rerun_job_calls, [11])
        self.assertEqual(client.rerun_failed_calls, [550])

    def test_does_not_fallback_to_rerun_failed_jobs_if_android_also_failed(self) -> None:
        clock = FakeClock()
        client = FakeGitHubClient(
            run_sequence=[
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
            ],
            attempt_jobs={
                1: [_job(2, "build-android", conclusion="failure"), _job(11)],
            },
            annotations={11: [RUNNER_NOT_ACQUIRED_ANNOTATION]},
            rerun_job_errors={11: mod.GitHubApiError(403, "Forbidden")},
        )

        with self.assertRaises(mod.GitHubApiError):
            mod.monitor_and_retry(
                client,
                self._config(),
                sleep_fn=clock.sleep,
                monotonic_fn=clock.monotonic,
                summary_path="",
            )
        self.assertEqual(client.rerun_failed_calls, [])

    def test_exits_cleanly_on_ios_success_even_if_another_job_failed(self) -> None:
        clock = FakeClock()
        client = FakeGitHubClient(
            run_sequence=[{"run_attempt": 2, "status": "completed", "conclusion": "failure"}],
            attempt_jobs={
                2: [
                    _job(2, "build-windows", conclusion="failure"),
                    _job(22, conclusion="success", runner_name="mac-4"),
                ]
            },
        )

        rc = mod.monitor_and_retry(
            client,
            self._config(),
            sleep_fn=clock.sleep,
            monotonic_fn=clock.monotonic,
            summary_path="",
        )
        self.assertEqual(rc, 0)
        self.assertEqual(client.rerun_job_calls, [])

    def test_waits_for_attempt_increment_despite_stale_read_after_rerun(self) -> None:
        clock = FakeClock()
        client = FakeGitHubClient(
            run_sequence=[
                # Attempt 1 completed + recheck after backoff
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                # Stale status flip without attempt increment, then attempt 2 registered
                {"run_attempt": 1, "status": "queued", "conclusion": None},
                {"run_attempt": 2, "status": "queued", "conclusion": None},
                # Brief stale read of attempt 1 completed on next loop iteration before attempt 2 completes
                {"run_attempt": 1, "status": "completed", "conclusion": "failure"},
                {"run_attempt": 2, "status": "completed", "conclusion": "success"},
            ],
            attempt_jobs={
                1: [_job(11)],
                2: [_job(22, conclusion="success", runner_name="mac-5")],
            },
            annotations={11: [RUNNER_NOT_ACQUIRED_ANNOTATION]},
        )

        rc = mod.monitor_and_retry(
            client,
            self._config(),
            sleep_fn=clock.sleep,
            monotonic_fn=clock.monotonic,
            summary_path="",
        )
        self.assertEqual(rc, 0)
        self.assertEqual(client.rerun_job_calls, [11])


if __name__ == "__main__":
    unittest.main()
