"""Store extracted numbered personality entries and their token provenance.

Run after OCR ingestion and personalities classification:
    python -m scripts.ingest_personality_entries --report-id 1 --dry-run
    python -m scripts.ingest_personality_entries --report-id 1

Requires scripts.extract_personality_entries (the revised extractor) and
src.database.get_connection from the existing thesis project.

Safety: one atomic transaction per report; no automatic overwrite of existing
entries (including pending ones), and no modifications to OCR tokens.
"""

from __future__ import annotations

import argparse
import json
from collections import Counter

from src.database import get_connection
from scripts.extract_personality_entries import (
    read_tokens,
    extract_entries,
    entry_payload,
    find_number_marker,
    reconstruct,
)


def prepare_entries(tokens, max_number_gap: int):
    entries, prefix, issues = extract_entries(tokens, max_number_gap=max_number_gap)
    if not entries:
        raise ValueError("No numbered entries detected; nothing to ingest")

    seen = set()
    prepared = []
    for entry in entries:
        payload = entry_payload(entry)
        number = payload["entry_number"]
        if number in seen:
            raise ValueError(f"Duplicate personality number: {number}")
        seen.add(number)

        marker = find_number_marker(entry.tokens, 0)
        if marker is None or marker[0] != number:
            raise ValueError(f"Invalid leading label on entry {number}")
        label_count = marker[1]
        label_ids = {t.token_id for t in entry.tokens[:label_count]}

        # The extractor may introduce a synthetic tail token for '1.NAME'.
        # Such a token repeats an original token ID; only link it once.
        linked = []
        linked_ids = set()
        for t in entry.tokens:
            if t.token_id in linked_ids:
                continue
            linked_ids.add(t.token_id)
            linked.append((t.token_id, "number_label" if t.token_id in label_ids else "body"))

        if not linked:
            raise ValueError(f"Entry {number} has no linked tokens")
        prepared.append((payload, linked))

    all_ids = [token_id for _, links in prepared for token_id, _ in links]
    duplicates = [tid for tid, n in Counter(all_ids).items() if n != 1]
    if duplicates:
        raise ValueError(f"Token assigned to multiple entries: {duplicates[:10]}")

    source_ids = {t.token_id for t in tokens}
    if not set(all_ids).issubset(source_ids):
        raise ValueError("Entries contain tokens outside the source report")

    return prepared, prefix, issues


def ingest_entries(connection, report_id, prepared, *, dry_run=False):
    """Returns number inserted; skips whole report if any entries already exist."""
    with connection.cursor() as cursor:
        # Serialize competing ingesters for the same report.
        cursor.execute("SELECT report_id FROM report WHERE report_id = %s FOR UPDATE", (report_id,))
        if cursor.fetchone() is None:
            raise ValueError(f"Report {report_id} does not exist")

        cursor.execute(
            "SELECT COUNT(*) FROM personality_entry WHERE report_id = %s",
            (report_id,),
        )
        existing = cursor.fetchone()[0]
        if existing:
            raise ValueError(
                f"Report {report_id} already has {existing} personality entries. "
                "No changes made. Existing reviews and token links are protected."
            )

        # Validate all source tokens still belong to this report and to a
        # personalities page, before inserting any entries.
        all_ids = [tid for _, links in prepared for tid, _ in links]
        with connection.cursor() as check_cursor:
            check_cursor.execute(
                """
                SELECT t.token_id
                FROM token t
                JOIN ocr_region rg ON rg.region_id = t.region_id
                JOIN ocr_run o ON o.ocr_run_id = rg.ocr_run_id
                JOIN page p ON p.page_id = o.page_id
                WHERE t.token_id = ANY(%s::BIGINT[])
                  AND p.report_id = %s
                  AND p.page_type = 'personalities'
                """,
                (all_ids, report_id),
            )
            valid_ids = {row[0] for row in check_cursor.fetchall()}
        if valid_ids != set(all_ids):
            missing = sorted(set(all_ids) - valid_ids)
            raise ValueError(
                f"{len(missing)} token(s) not linked to personalities pages "
                f"in report {report_id}: {missing[:10]}"
            )

        if dry_run:
            return 0

        for payload, links in prepared:
            status = "needs_attention" if payload["needs_review"] else "pending"
            cursor.execute(
                """
                INSERT INTO personality_entry (
                    report_id, entry_number, extracted_raw_text, extracted_text,
                    extracted_name, extracted_description, review_status,
                    extraction_warnings
                )
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s::jsonb)
                RETURNING personality_entry_id
                """,
                (
                    report_id,
                    payload["entry_number"],
                    payload["raw_text"],
                    payload["corrected_text"],
                    payload["name"],
                    payload["description"],
                    status,
                    json.dumps(payload["review_flags"], ensure_ascii=False),
                ),
            )
            entry_id = cursor.fetchone()[0]
            for position, (token_id, role) in enumerate(links, start=1):
                cursor.execute(
                    """
                    INSERT INTO personality_entry_token
                        (personality_entry_id, token_id, position_in_entry, token_role)
                    VALUES (%s, %s, %s, %s)
                    """,
                    (entry_id, token_id, position, role),
                )

    return len(prepared)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report-id", type=int, required=True)
    parser.add_argument("--max-number-gap", type=int, default=1)
    parser.add_argument("--dry-run", action="store_true", help="Preview without writing")
    args = parser.parse_args()
    if args.report_id <= 0 or args.max_number_gap < 1:
        parser.error("--report-id and --max-number-gap must be positive")

    tokens = read_tokens(args.report_id)
    if not tokens:
        raise SystemExit(f"No personalities tokens for report {args.report_id}")
    prepared, prefix, issues = prepare_entries(tokens, args.max_number_gap)

    print(f"Report {args.report_id}: {len(tokens)} tokens, {len(prepared)} entries")
    print(f"Unassigned header/prefix tokens: {len(prefix)}")
    if prefix:
        print(f"Prefix preview: {reconstruct(prefix)[:160]}")
    for issue in issues:
        print(f"WARNING: {issue}")
    flagged = [payload["entry_number"] for payload, _ in prepared if payload["needs_review"]]
    print(f"Entries needing attention: {len(flagged)}")
    if flagged:
        print(f"Flagged entry numbers (first 30): {flagged[:30]}")

    with get_connection() as connection:
        count = ingest_entries(connection, args.report_id, prepared, dry_run=args.dry_run)
        if args.dry_run:
            # Explicit rollback of read/lock transaction; commits nothing.
            connection.rollback()
            print("DRY RUN: no database changes")
        else:
            connection.commit()
            print(f"Inserted {count} entries and {sum(len(x) for _, x in prepared)} token links")


if __name__ == "__main__":
    main()
