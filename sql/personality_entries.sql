-- Add personality-entry extraction and review tables.
-- Safe for an existing database: no DROP TABLE or changes to OCR tables.
-- Run once with: psql -v ON_ERROR_STOP=1 -d thesis -f 001_personality_entries.sql

BEGIN;

CREATE TABLE IF NOT EXISTS personality_entry (
    personality_entry_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    report_id BIGINT NOT NULL
        REFERENCES report(report_id) ON DELETE CASCADE,
    entry_number INTEGER NOT NULL CHECK (entry_number > 0),

    -- Immutable extraction snapshot. Never silently overwrite during re-extraction.
    extracted_raw_text TEXT NOT NULL,
    extracted_text TEXT NOT NULL,
    extracted_name TEXT,
    extracted_description TEXT,

    -- Explicit human edits, separate from machine-extracted fields.
    reviewed_name TEXT,
    reviewed_description TEXT,
    review_status TEXT NOT NULL DEFAULT 'pending'
        CHECK (review_status IN ('pending', 'needs_attention', 'reviewed')),
    extraction_warnings JSONB NOT NULL DEFAULT '[]'::jsonb
        CHECK (jsonb_typeof(extraction_warnings) = 'array'),
    review_notes TEXT,
    reviewed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT personality_entry_report_number_unique
        UNIQUE (report_id, entry_number),
    CONSTRAINT personality_entry_reviewed_at_check
        CHECK (review_status <> 'reviewed' OR reviewed_at IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS personality_entry_token (
    personality_entry_id BIGINT NOT NULL
        REFERENCES personality_entry(personality_entry_id) ON DELETE CASCADE,
    token_id BIGINT NOT NULL
        REFERENCES token(token_id) ON DELETE RESTRICT,
    position_in_entry INTEGER NOT NULL CHECK (position_in_entry > 0),
    token_role TEXT NOT NULL DEFAULT 'body'
        CHECK (token_role IN ('number_label', 'body')),

    PRIMARY KEY (personality_entry_id, position_in_entry),
    CONSTRAINT personality_entry_token_member_unique
        UNIQUE (personality_entry_id, token_id),
    CONSTRAINT personality_entry_token_single_owner_unique
        UNIQUE (token_id)
);

CREATE INDEX IF NOT EXISTS idx_personality_entry_report_status
    ON personality_entry(report_id, review_status, entry_number);

CREATE INDEX IF NOT EXISTS idx_personality_entry_token_token
    ON personality_entry_token(token_id);

COMMENT ON TABLE personality_entry IS
    'Numbered source-level personality entries extracted from a report; not deduplicated historical people.';
COMMENT ON TABLE personality_entry_token IS
    'Ordered links to actual OCR tokens, including the numbered entry label.';
COMMENT ON COLUMN personality_entry.extracted_text IS
    'Text reconstructed from the analytical token layer at extraction time; a snapshot, not automatically synchronized.';
COMMENT ON COLUMN personality_entry.reviewed_name IS
    'Optional human-supplied name; NULL means retain extracted_name.';
COMMENT ON COLUMN personality_entry.reviewed_description IS
    'Optional human-supplied description; NULL means retain extracted_description.';

COMMIT;
