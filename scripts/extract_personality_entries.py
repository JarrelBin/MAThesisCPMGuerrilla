#!/usr/bin/env python3
"""Extract numbered personality-list entries from existing PostgreSQL OCR tokens.

Reads ONLY through get_report_tokens(report_id, 'personalities'). Does not write
or modify the database. Produces JSONL, CSV, and a JSON summary for review.

Requirements:
    pip install 'psycopg[binary]' python-dotenv

Usage:
    python extract_personality_entries.py --report-id 1 --output-dir output/personality_1
    python extract_personality_entries.py --report-id 1 --env-file .env
    python extract_personality_entries.py --self-test

Environment (libpq compatible): DATABASE_URL, or PGHOST/PGPORT/PGDATABASE/
PGUSER/PGPASSWORD. DB_HOST/DB_PORT/DB_NAME/DB_USER/DB_PASSWORD are also accepted.
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import re
import sys
import unittest
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

# Only accept short numbered list markers such as "1.", "2 .", or "3.TITLE".
# Do not mistake dates, bare numbers, or parentheses references for entry labels.
NUMBER_WITH_PERIOD = re.compile(r"^\s*(\d{1,3})\s*[.,):\-]\s*(.*?)\s*$", re.DOTALL)
BARE_NUMBER = re.compile(r"^\s*(\d{1,3})\s*$")
DASHES = {"-", "–", "—", "−"}


@dataclass
class OCRToken:
    token_id: int
    report_id: int
    report_page_number: int | None
    source_page_number: int | None
    token: str
    raw_token: str
    correction_reviewed: bool | None = None
    was_corrected: bool | None = None


@dataclass
class Entry:
    report_id: int
    entry_number: int
    tokens: list[OCRToken] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)


def source_sort_key(t: OCRToken, position: int) -> tuple[int, int, int]:
    # Query already sorts by report_page_number, position_in_page, token_id.
    # Retain this stable key for grouping diagnostics.
    return (
        t.report_page_number if t.report_page_number is not None else 10**9,
        t.source_page_number if t.source_page_number is not None else 10**9,
        position,
    )


def read_tokens(report_id: int) -> list[OCRToken]:
    try:
        import psycopg
        from psycopg.rows import dict_row
    except ImportError as exc:
        raise SystemExit("Install dependency: pip install 'psycopg[binary]' python-dotenv") from exc

    dsn = os.getenv("DATABASE_URL") or os.getenv("POSTGRES_DSN")
    if dsn:
        connection_args: dict[str, Any] = {"conninfo": dsn}
    else:
        fallback = {
            "host": ("PGHOST", "DB_HOST"),
            "port": ("PGPORT", "DB_PORT"),
            "dbname": ("PGDATABASE", "DB_NAME"),
            "user": ("PGUSER", "DB_USER"),
            "password": ("PGPASSWORD", "DB_PASSWORD"),
        }
        connection_args = {}
        for key, names in fallback.items():
            value = next((os.environ[n] for n in names if os.getenv(n)), None)
            if value is not None:
                connection_args[key] = value

    # Read-only session; the SQL call itself is a SELECT. No DDL or DML here.
    rows: list[dict[str, Any]] = []
    with psycopg.connect(**connection_args, row_factory=dict_row) as conn:
        with conn.cursor() as cur:
            cur.execute("SET TRANSACTION READ ONLY")
            cur.execute(
                """
                SELECT token_id, report_id, report_page_number,
                       source_page_number, page_type, position_in_page,
                       raw_token, token, token_type,
                       correction_reviewed, was_corrected
                  FROM get_report_tokens(%s::BIGINT, 'personalities'::TEXT)
                 ORDER BY report_page_number NULLS LAST,
                          source_page_number NULLS LAST,
                          position_in_page NULLS LAST, token_id
                """,
                (report_id,),
            )
            rows = cur.fetchall()

    result: list[OCRToken] = []
    for row in rows:
        if row["report_id"] != report_id:
            raise ValueError("Function returned a token belonging to a different report")
        if row["page_type"] != "personalities":
            raise ValueError("Function returned a page not classified as personalities")
        result.append(
            OCRToken(
                token_id=int(row["token_id"]),
                report_id=int(row["report_id"]),
                report_page_number=row["report_page_number"],
                source_page_number=row["source_page_number"],
                token=str(row["token"] or ""),
                raw_token=str(row["raw_token"] or ""),
                correction_reviewed=row["correction_reviewed"],
                was_corrected=row["was_corrected"],
            )
        )
    return result


def find_number_marker(tokens: list[OCRToken], i: int) -> tuple[int, int, str] | None:
    """Return (entry_number, tokens_consumed, tail_after_label).

    Supports '5.', '5,', '5 .', '5 ,', and '5.Name'. If a marker and the following
    content share an OCR token, the original token ID remains in provenance.
    """
    value = tokens[i].token.strip()
    match = NUMBER_WITH_PERIOD.match(value)
    if match:
        tail = match.group(2)
        # A decimal value like 5.2 is not a list marker.
        if tail and tail[0].isdigit():
            return None
        return int(match.group(1)), 1, tail

    # Occasionally OCR separates the number and full stop.
    if BARE_NUMBER.match(value) and i + 1 < len(tokens):
        following = tokens[i + 1].token.strip()
        if following in {".", ",", ")", ":", "-"}:
            return int(value), 2, ""
        if following[:1] in {".", ",", ")", ":", "-"} and len(following) > 1 and not following[1].isdigit():
            return int(value), 2, following[1:].strip()
    return None


def reconstruct(tokens: list[OCRToken], raw: bool = False) -> str:
    parts = [t.raw_token if raw else t.token for t in tokens]
    text = " ".join(s.strip() for s in parts if s and s.strip())
    text = re.sub(r"\s+", " ", text)
    text = re.sub(r"\s+([,.;:!?%)\]])", r"\1", text)
    text = re.sub(r"([([])\s+", r"\1", text)
    return text.strip()


def parse_name_and_description(tokens: list[OCRToken]) -> tuple[str | None, str | None]:
    """Split using an explicit colon/dash near the start, otherwise do not guess.

    It is unsafe to infer names solely by word count in historical/OCR material.
    """
    for i, t in enumerate(tokens[:22]):
        word = t.token.strip()
        if not word:
            continue
        if word in {":", *DASHES}:
            if i >= 1:
                name, desc = reconstruct(tokens[:i]), reconstruct(tokens[i + 1 :])
                if name and desc:
                    return name.strip(" :-–—"), desc
        # Handles 'CHOO: Subject...' in a single token.
        # Avoid splitting an initial title or abbreviation on incidental punctuation.
        if i >= 1 and ":" in word:
            left, right = word.split(":", 1)
            if left:
                name = reconstruct(tokens[:i] + [replace_text(t, left)])
                desc = reconstruct([replace_text(t, right)] + tokens[i + 1 :])
                if name and desc:
                    return name, desc
    return None, None


def replace_text(token: OCRToken, new_text: str) -> OCRToken:
    return OCRToken(
        token_id=token.token_id,
        report_id=token.report_id,
        report_page_number=token.report_page_number,
        source_page_number=token.source_page_number,
        token=new_text,
        raw_token=token.raw_token,
        correction_reviewed=token.correction_reviewed,
        was_corrected=token.was_corrected,
    )


def extract_entries(
    tokens: list[OCRToken], max_number_gap: int = 1
) -> tuple[list[Entry], list[OCRToken], list[str]]:
    """Find sequential entry markers in corrected token order.

    An entry can continue across physical pages. A number not matching the next
    expected entry is left in the body rather than split into a false entry.
    """
    if max_number_gap < 1:
        raise ValueError("max_number_gap must be at least 1")
    entries: list[Entry] = []
    prefix: list[OCRToken] = []
    issues: list[str] = []
    current: Entry | None = None
    expected = 1
    i = 0

    while i < len(tokens):
        marker = find_number_marker(tokens, i)
        if marker:
            number, consumed, tail = marker
            if expected <= number <= expected + max_number_gap - 1:
                if number != expected:
                    issues.append(f"Missing numbered entry before {number}: expected {expected}")
                current = Entry(report_id=tokens[i].report_id, entry_number=number)
                if number != expected:
                    current.warnings.append("number_gap")
                entries.append(current)
                expected = number + 1
                # The number marker is not included in entry_text, but its token
                # ID is explicitly included as label_token_ids in the export.
                current.tokens.extend(tokens[i : i + consumed])
                if tail:
                    current.tokens.append(replace_text(tokens[i + consumed - 1], tail))
                i += consumed
                continue

        if current is None:
            prefix.append(tokens[i])
        else:
            current.tokens.append(tokens[i])
        i += 1

    if not entries:
        issues.append("No sequential '1.' entry label found. Check OCR reading order.")
    return entries, prefix, issues


def entry_payload(entry: Entry) -> dict[str, Any]:
    # Remove entry marker text from body without discarding source token IDs.
    marker = find_number_marker(entry.tokens, 0)
    assert marker is not None, "Each entry must begin with its numbered label"
    _, consumed, tail = marker
    body = entry.tokens[consumed:]
    # A token like "1.AH" becomes a synthetic leading body token with the same ID.
    if tail:
        # extract_entries already prepended the tail token after the original label.
        pass
    name, description = parse_name_and_description(body)
    pages = list(dict.fromkeys(t.report_page_number for t in entry.tokens))
    src_pages = list(dict.fromkeys(t.source_page_number for t in entry.tokens))
    ids = list(dict.fromkeys(t.token_id for t in entry.tokens))
    raw_text = reconstruct(body, raw=True)
    corrected_text = reconstruct(body)

    flags = list(entry.warnings)
    if name is None:
        flags.append("name_description_separator_not_found")
    if len(body) < 3:
        flags.append("very_short_entry")
    if len(pages) > 1:
        flags.append("spans_multiple_pages_check_headers")
    if any(t.was_corrected and t.correction_reviewed is not True for t in entry.tokens):
        flags.append("unreviewed_ocr_corrections")
    if len(body) > 600:
        flags.append("unusually_long_entry_possible_missed_number")

    return {
        "report_id": entry.report_id,
        "entry_number": entry.entry_number,
        "name": name,
        "description": description,
        "corrected_text": corrected_text,
        "raw_text": raw_text,
        "report_page_numbers": pages,
        "source_page_numbers": src_pages,
        "first_token_id": ids[0],
        "last_token_id": ids[-1],
        "number_label_token_ids": [t.token_id for t in entry.tokens[:consumed]],
        "token_ids": ids,
        "token_count": len(ids),
        "review_flags": flags,
        "needs_review": bool(flags),
    }


def write_outputs(
    report_id: int,
    output_dir: Path,
    tokens: list[OCRToken],
    max_number_gap: int,
) -> dict[str, Any]:
    entries, prefix, issues = extract_entries(tokens, max_number_gap=max_number_gap)
    payloads = [entry_payload(e) for e in entries]
    output_dir.mkdir(parents=True, exist_ok=True)

    jsonl_path = output_dir / f"report_{report_id}_personality_entries.jsonl"
    csv_path = output_dir / f"report_{report_id}_personality_entries.csv"
    summary_path = output_dir / f"report_{report_id}_personality_summary.json"

    with jsonl_path.open("w", encoding="utf-8") as f:
        for item in payloads:
            f.write(json.dumps(item, ensure_ascii=False) + "\n")

    columns = [
        "report_id", "entry_number", "name", "description", "corrected_text",
        "raw_text", "report_page_numbers", "source_page_numbers",
        "first_token_id", "last_token_id", "number_label_token_ids", "token_ids",
        "token_count", "review_flags", "needs_review",
    ]
    with csv_path.open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=columns)
        writer.writeheader()
        for item in payloads:
            writer.writerow({
                key: json.dumps(item[key], ensure_ascii=False)
                if isinstance(item[key], list) else item[key]
                for key in columns
            })

    grouped_pages = list(dict.fromkeys(
        (t.report_page_number, t.source_page_number) for t in tokens
    ))
    summary = {
        "report_id": report_id,
        "page_type": "personalities",
        "pages": [
            {"report_page_number": p, "source_page_number": s}
            for p, s in grouped_pages
        ],
        "token_count": len(tokens),
        "entry_count": len(entries),
        "entry_numbers": [e.entry_number for e in entries],
        "entries_needing_review": sum(1 for e in payloads if e["needs_review"]),
        "unassigned_prefix_text": reconstruct(prefix),
        "unassigned_prefix_token_ids": [t.token_id for t in prefix],
        "issues": issues,
        "limitations": (
            "Only token reading order is available; original two-column layout and "
            "line boundaries cannot be reliably reconstructed without OCR region "
            "coordinates. Numbered spans are candidates requiring human review."
        ),
    }
    summary_path.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return summary


def fixture_token(i: int, value: str, page: int = 1) -> OCRToken:
    return OCRToken(i, 1, page, page + 21, value, value)


class ExtractionTests(unittest.TestCase):
    def test_two_entries_and_cross_reference(self) -> None:
        words = "APPENDIX A 1. SEP CHONG AH HON : Subject of statement . 2. CT AH YUEN (f) - Wife of CT ALI (11) .".split()
        entries, prefix, issues = extract_entries([fixture_token(i, w) for i, w in enumerate(words, 1)])
        self.assertEqual([e.entry_number for e in entries], [1, 2])
        self.assertEqual(reconstruct(prefix), "APPENDIX A")
        self.assertEqual(issues, [])
        self.assertEqual(entry_payload(entries[0])["name"], "SEP CHONG AH HON")
        self.assertIn("(11)", entry_payload(entries[1])["description"])

    def test_continuation_across_pages(self) -> None:
        words = [fixture_token(1, "1."), fixture_token(2, "CT"), fixture_token(3, "A"),
                 fixture_token(4, ":"), fixture_token(5, "continued", 2),
                 fixture_token(6, "2.", 2), fixture_token(7, "CT", 2),
                 fixture_token(8, "B", 2), fixture_token(9, ":", 2),
                 fixture_token(10, "description", 2)]
        entries, _, _ = extract_entries(words)
        self.assertEqual(len(entries), 2)
        self.assertEqual(entry_payload(entries[0])["report_page_numbers"], [1, 2])

    def test_split_number_marker(self) -> None:
        values = "1 . CT A : first 2 . CT B : second".split()
        entries, _, _ = extract_entries([fixture_token(i, w) for i, w in enumerate(values, 1)])
        self.assertEqual([e.entry_number for e in entries], [1, 2])

    def test_reject_decimal_and_unexpected_number(self) -> None:
        values = "1. CT A : age 25.2 and 49. people 2. CT B : another".split()
        entries, _, _ = extract_entries([fixture_token(i, w) for i, w in enumerate(values, 1)])
        self.assertEqual([e.entry_number for e in entries], [1, 2])

    def test_103_comma_does_not_merge_later_entries(self) -> None:
        values = []
        for number in range(1, 133):
            values.extend([f"{number}{',' if number == 103 else '.'}", "CT", "NAME", "-", "biography"])
        entries, _, issues = extract_entries([fixture_token(i, v) for i, v in enumerate(values, 1)])
        self.assertEqual(len(entries), 132)
        self.assertEqual([e.entry_number for e in entries[-3:]], [130, 131, 132])
        self.assertEqual(issues, [])

    def test_comma_label_after_sequential_start(self) -> None:
        values = "1. CT A - biography 2. CT B - biography 3, CT C - biography 4. CT D - biography".split()
        entries, _, issues = extract_entries([fixture_token(i, v) for i, v in enumerate(values, 1)])
        self.assertEqual([e.entry_number for e in entries], [1, 2, 3, 4])
        self.assertEqual(issues, [])

    def test_split_comma_marker(self) -> None:
        values = "1 . CT A - biography 2 , CT B - biography 3 . CT C - biography".split()
        entries, _, _ = extract_entries([fixture_token(i, v) for i, v in enumerate(values, 1)])
        self.assertEqual([e.entry_number for e in entries], [1, 2, 3])

    def test_reject_numeric_comma(self) -> None:
        values = "1. CT A : 1,000 people 2. CT B : description".split()
        entries, _, _ = extract_entries([fixture_token(i, v) for i, v in enumerate(values, 1)])
        self.assertEqual([e.entry_number for e in entries], [1, 2])

    def test_inline_label_and_content(self) -> None:
        values = ["1.CT", "A", ":", "description", "2.", "CT", "B", ":", "more"]
        entries, _, _ = extract_entries([fixture_token(i, w) for i, w in enumerate(values, 1)])
        self.assertEqual(entry_payload(entries[0])["name"], "CT A")
        self.assertEqual(len(entries), 2)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report-id", type=int, help="Existing PostgreSQL report_id")
    parser.add_argument("--output-dir", type=Path, default=Path("personality_output"))
    parser.add_argument("--env-file", type=Path, default=Path(".env"))
    parser.add_argument("--max-number-gap", type=int, default=1,
                        help="1 = strict consecutive numbers (default); 2 allows one missing label")
    parser.add_argument("--self-test", action="store_true", help="Run parser tests without database")
    args = parser.parse_args()

    if args.self_test:
        unittest.main(argv=[sys.argv[0]], exit=False, verbosity=2)
        return
    if args.report_id is None or args.report_id <= 0:
        parser.error("--report-id must be a positive integer")
    if args.max_number_gap < 1:
        parser.error("--max-number-gap must be >= 1")

    if args.env_file.is_file():
        try:
            from dotenv import load_dotenv
        except ImportError as exc:
            raise SystemExit("Install dependency: pip install python-dotenv") from exc
        load_dotenv(args.env_file, override=False)

    tokens = read_tokens(args.report_id)
    if not tokens:
        print(f"No personality tokens found for report_id={args.report_id}; no files written.")
        return
    summary = write_outputs(args.report_id, args.output_dir, tokens, args.max_number_gap)
    print(f"Report {args.report_id}: {len(summary['pages'])} personality page(s), "
          f"{summary['entry_count']} numbered entries, "
          f"{summary['entries_needing_review']} requiring review.")
    print(f"Files written to: {args.output_dir.resolve()}")
    for issue in summary["issues"]:
        print(f"WARNING: {issue}")


if __name__ == "__main__":
    main()