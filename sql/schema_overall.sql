--
-- PostgreSQL database dump
--

\restrict Tf8Be4Z5dCU3kc0WTDfQ4xDRJx4ecQHRjkkPWIESYmnWBnmdgZBjwbFnvjpPR5K

-- Dumped from database version 19.0 (Ubuntu 19.0-2.pgdg24.04+1)
-- Dumped by pg_dump version 19.0 (Ubuntu 19.0-2.pgdg24.04+1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: get_report_text(bigint); Type: FUNCTION; Schema: public; Owner: digital_history
--

CREATE FUNCTION public.get_report_text(requested_report_id bigint) RETURNS text
    LANGUAGE sql STABLE
    AS $$
    SELECT STRING_AGG(
        token,
        ' '
        ORDER BY
            report_page_number,
            position_in_page
    )
    FROM analytical_token
    WHERE report_id = requested_report_id
      AND page_type IN (
          'report',
          'personalities'
      );
$$;


ALTER FUNCTION public.get_report_text(requested_report_id bigint) OWNER TO digital_history;

--
-- Name: get_report_tokens(bigint, text); Type: FUNCTION; Schema: public; Owner: digital_history
--

CREATE FUNCTION public.get_report_tokens(requested_report_id bigint, requested_page_type text DEFAULT 'all'::text) RETURNS TABLE(token_id bigint, report_id bigint, report_page_number integer, source_page_number integer, page_type text, position_in_page integer, raw_token text, token text, token_type text, correction_reviewed boolean, was_corrected boolean)
    LANGUAGE sql STABLE
    AS $$
    SELECT
        a.token_id,
        a.report_id,
        a.report_page_number,
        a.source_page_number,
        a.page_type,
        a.position_in_page,
        a.raw_token,
        a.token,
        a.token_type,
        a.correction_reviewed,
        a.was_corrected

    FROM analytical_token a

    WHERE
        a.report_id = requested_report_id
        AND (
            requested_page_type = 'all'
            OR a.page_type = requested_page_type
        )

    ORDER BY
        a.report_page_number,
        a.position_in_page,
        a.token_id;
$$;


ALTER FUNCTION public.get_report_tokens(requested_report_id bigint, requested_page_type text) OWNER TO digital_history;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: ocr_region; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ocr_region (
    region_id bigint NOT NULL,
    ocr_run_id bigint NOT NULL,
    region_index integer NOT NULL,
    raw_text text NOT NULL,
    confidence double precision,
    x_min integer,
    y_min integer,
    x_max integer,
    y_max integer,
    polygon jsonb,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT ocr_region_check CHECK (((x_min IS NULL) OR (x_max IS NULL) OR (x_min <= x_max))),
    CONSTRAINT ocr_region_check1 CHECK (((y_min IS NULL) OR (y_max IS NULL) OR (y_min <= y_max))),
    CONSTRAINT ocr_region_confidence_check CHECK (((confidence IS NULL) OR ((confidence >= (0)::double precision) AND (confidence <= (1)::double precision)))),
    CONSTRAINT ocr_region_region_index_check CHECK ((region_index > 0))
);


ALTER TABLE public.ocr_region OWNER TO postgres;

--
-- Name: ocr_run; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ocr_run (
    ocr_run_id bigint NOT NULL,
    page_id bigint NOT NULL,
    engine text NOT NULL,
    engine_version text,
    framework_version text,
    model_name text,
    model_version text,
    language text,
    parameters jsonb DEFAULT '{}'::jsonb NOT NULL,
    raw_output_path text,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE public.ocr_run OWNER TO postgres;

--
-- Name: page; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.page (
    page_id bigint NOT NULL,
    source_file_id bigint NOT NULL,
    report_id bigint,
    source_page_number integer NOT NULL,
    corpus_page_number integer NOT NULL,
    report_page_number integer,
    image_path text NOT NULL,
    width integer,
    height integer,
    dpi integer,
    page_type text DEFAULT 'unknown'::text NOT NULL,
    page_type_reviewed boolean DEFAULT false NOT NULL,
    is_report_front_page boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT page_corpus_page_number_check CHECK ((corpus_page_number > 0)),
    CONSTRAINT page_dpi_check CHECK (((dpi IS NULL) OR (dpi > 0))),
    CONSTRAINT page_height_check CHECK (((height IS NULL) OR (height > 0))),
    CONSTRAINT page_page_type_check CHECK ((page_type = ANY (ARRAY['report'::text, 'front_matter'::text, 'unknown'::text, 'sketch'::text, 'personalities'::text]))),
    CONSTRAINT page_report_page_number_check CHECK (((report_page_number IS NULL) OR (report_page_number > 0))),
    CONSTRAINT page_source_page_number_check CHECK ((source_page_number > 0)),
    CONSTRAINT page_width_check CHECK (((width IS NULL) OR (width > 0)))
);


ALTER TABLE public.page OWNER TO postgres;

--
-- Name: report; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.report (
    report_id bigint NOT NULL,
    corpus_id bigint NOT NULL,
    report_sequence integer,
    report_ref_raw text,
    report_ref text,
    title text,
    report_date date,
    notes text,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT report_report_sequence_check CHECK (((report_sequence IS NULL) OR (report_sequence > 0)))
);


ALTER TABLE public.report OWNER TO postgres;

--
-- Name: token; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.token (
    token_id bigint NOT NULL,
    region_id bigint NOT NULL,
    part_index integer,
    position_in_region integer NOT NULL,
    position_in_page integer NOT NULL,
    raw_token text NOT NULL,
    token_type text NOT NULL,
    correction_reviewed boolean DEFAULT false NOT NULL,
    correction_reviewed_at timestamp with time zone,
    x_min integer,
    y_min integer,
    x_max integer,
    y_max integer,
    char_start integer,
    char_end integer,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    is_excluded boolean DEFAULT false NOT NULL,
    exclusion_reason text,
    CONSTRAINT token_char_end_check CHECK (((char_end IS NULL) OR (char_end >= 0))),
    CONSTRAINT token_char_start_check CHECK (((char_start IS NULL) OR (char_start >= 0))),
    CONSTRAINT token_check CHECK (((char_start IS NULL) OR (char_end IS NULL) OR (char_start <= char_end))),
    CONSTRAINT token_check1 CHECK (((x_min IS NULL) OR (x_max IS NULL) OR (x_min <= x_max))),
    CONSTRAINT token_check2 CHECK (((y_min IS NULL) OR (y_max IS NULL) OR (y_min <= y_max))),
    CONSTRAINT token_part_index_check CHECK (((part_index IS NULL) OR (part_index > 0))),
    CONSTRAINT token_position_in_page_check CHECK ((position_in_page > 0)),
    CONSTRAINT token_position_in_region_check CHECK ((position_in_region > 0)),
    CONSTRAINT token_token_type_check CHECK ((token_type = ANY (ARRAY['word'::text, 'number'::text, 'punctuation'::text])))
);


ALTER TABLE public.token OWNER TO postgres;

--
-- Name: token_correction; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.token_correction (
    correction_id bigint NOT NULL,
    token_id bigint NOT NULL,
    corrected_token text NOT NULL,
    method text NOT NULL,
    confidence double precision,
    accepted boolean DEFAULT false NOT NULL,
    notes text,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT token_correction_confidence_check CHECK (((confidence IS NULL) OR ((confidence >= (0)::double precision) AND (confidence <= (1)::double precision))))
);


ALTER TABLE public.token_correction OWNER TO postgres;

--
-- Name: analytical_token; Type: VIEW; Schema: public; Owner: postgres
--

CREATE VIEW public.analytical_token AS
 SELECT t.token_id,
    t.region_id,
    t.raw_token,
    COALESCE(c.corrected_token, t.raw_token) AS token,
    t.token_type,
    t.position_in_region,
    t.position_in_page,
    p.page_id,
    p.source_file_id,
    p.source_page_number,
    p.corpus_page_number,
    p.page_type,
    p.report_id,
    r.report_sequence,
    p.report_page_number,
    r.report_ref_raw,
    r.report_ref,
    t.correction_reviewed,
    (c.correction_id IS NOT NULL) AS was_corrected,
    c.correction_id,
    c.method AS correction_method
   FROM (((((public.token t
     JOIN public.ocr_region rg ON ((t.region_id = rg.region_id)))
     JOIN public.ocr_run o ON ((rg.ocr_run_id = o.ocr_run_id)))
     JOIN public.page p ON ((o.page_id = p.page_id)))
     LEFT JOIN public.report r ON ((p.report_id = r.report_id)))
     LEFT JOIN public.token_correction c ON (((c.token_id = t.token_id) AND (c.accepted = true))))
  WHERE (t.is_excluded = false);


ALTER VIEW public.analytical_token OWNER TO postgres;

--
-- Name: corpus; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.corpus (
    corpus_id bigint NOT NULL,
    name text NOT NULL,
    description text,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL
);


ALTER TABLE public.corpus OWNER TO postgres;

--
-- Name: corpus_corpus_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.corpus ALTER COLUMN corpus_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.corpus_corpus_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: correction_candidate; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.correction_candidate (
    candidate_id bigint NOT NULL,
    token_id bigint NOT NULL,
    method text NOT NULL,
    suggested_token text,
    confidence double precision,
    details jsonb,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT correction_candidate_confidence_check CHECK (((confidence IS NULL) OR ((confidence >= (0.0)::double precision) AND (confidence <= (1.0)::double precision))))
);


ALTER TABLE public.correction_candidate OWNER TO postgres;

--
-- Name: correction_candidate_candidate_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.correction_candidate_candidate_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.correction_candidate_candidate_id_seq OWNER TO postgres;

--
-- Name: correction_candidate_candidate_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.correction_candidate_candidate_id_seq OWNED BY public.correction_candidate.candidate_id;


--
-- Name: ocr_region_region_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.ocr_region ALTER COLUMN region_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.ocr_region_region_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: ocr_run_ocr_run_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.ocr_run ALTER COLUMN ocr_run_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.ocr_run_ocr_run_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: page_page_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.page ALTER COLUMN page_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.page_page_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: personality_entry; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.personality_entry (
    personality_entry_id bigint NOT NULL,
    report_id bigint NOT NULL,
    entry_number integer NOT NULL,
    extracted_raw_text text NOT NULL,
    extracted_text text NOT NULL,
    extracted_name text,
    extracted_description text,
    reviewed_name text,
    reviewed_description text,
    review_status text DEFAULT 'pending'::text NOT NULL,
    extraction_warnings jsonb DEFAULT '[]'::jsonb NOT NULL,
    review_notes text,
    reviewed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT personality_entry_entry_number_check CHECK ((entry_number > 0)),
    CONSTRAINT personality_entry_extraction_warnings_check CHECK ((jsonb_typeof(extraction_warnings) = 'array'::text)),
    CONSTRAINT personality_entry_review_status_check CHECK ((review_status = ANY (ARRAY['pending'::text, 'needs_attention'::text, 'reviewed'::text]))),
    CONSTRAINT personality_entry_reviewed_at_check CHECK (((review_status <> 'reviewed'::text) OR (reviewed_at IS NOT NULL)))
);


ALTER TABLE public.personality_entry OWNER TO postgres;

--
-- Name: TABLE personality_entry; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.personality_entry IS 'Numbered source-level personality entries extracted from a report; not deduplicated historical people.';


--
-- Name: COLUMN personality_entry.extracted_text; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.personality_entry.extracted_text IS 'Text reconstructed from the analytical token layer at extraction time; a snapshot, not automatically synchronized.';


--
-- Name: COLUMN personality_entry.reviewed_name; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.personality_entry.reviewed_name IS 'Optional human-supplied name; NULL means retain extracted_name.';


--
-- Name: COLUMN personality_entry.reviewed_description; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.personality_entry.reviewed_description IS 'Optional human-supplied description; NULL means retain extracted_description.';


--
-- Name: personality_entry_personality_entry_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.personality_entry ALTER COLUMN personality_entry_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.personality_entry_personality_entry_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: personality_entry_token; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.personality_entry_token (
    personality_entry_id bigint NOT NULL,
    token_id bigint NOT NULL,
    position_in_entry integer NOT NULL,
    token_role text DEFAULT 'body'::text NOT NULL,
    CONSTRAINT personality_entry_token_position_in_entry_check CHECK ((position_in_entry > 0)),
    CONSTRAINT personality_entry_token_token_role_check CHECK ((token_role = ANY (ARRAY['number_label'::text, 'body'::text])))
);


ALTER TABLE public.personality_entry_token OWNER TO postgres;

--
-- Name: TABLE personality_entry_token; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.personality_entry_token IS 'Ordered links to actual OCR tokens, including the numbered entry label.';


--
-- Name: qwen_vision_evidence; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.qwen_vision_evidence (
    evidence_id bigint NOT NULL,
    candidate_id bigint NOT NULL,
    model_name text NOT NULL,
    model_quantization text NOT NULL,
    transcription text NOT NULL,
    decision text NOT NULL,
    crop_path text NOT NULL,
    crop_box jsonb NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT qwen_vision_evidence_decision_check CHECK ((decision = ANY (ARRAY['SUPPORT'::text, 'CONTRADICT'::text, 'UNCERTAIN'::text])))
);


ALTER TABLE public.qwen_vision_evidence OWNER TO postgres;

--
-- Name: qwen_vision_evidence_evidence_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.qwen_vision_evidence ALTER COLUMN evidence_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.qwen_vision_evidence_evidence_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: report_report_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.report ALTER COLUMN report_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.report_report_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: source_file; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.source_file (
    source_file_id bigint NOT NULL,
    corpus_id bigint NOT NULL,
    filename text NOT NULL,
    source_path text NOT NULL,
    sha256 character(64) NOT NULL,
    page_count integer,
    file_sequence integer NOT NULL,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT source_file_file_sequence_check CHECK ((file_sequence > 0)),
    CONSTRAINT source_file_page_count_check CHECK (((page_count IS NULL) OR (page_count > 0)))
);


ALTER TABLE public.source_file OWNER TO postgres;

--
-- Name: source_file_source_file_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.source_file ALTER COLUMN source_file_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.source_file_source_file_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: token_correction_correction_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.token_correction ALTER COLUMN correction_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.token_correction_correction_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: token_token_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

ALTER TABLE public.token ALTER COLUMN token_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.token_token_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: correction_candidate candidate_id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.correction_candidate ALTER COLUMN candidate_id SET DEFAULT nextval('public.correction_candidate_candidate_id_seq'::regclass);


--
-- Name: corpus corpus_name_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.corpus
    ADD CONSTRAINT corpus_name_key UNIQUE (name);


--
-- Name: corpus corpus_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.corpus
    ADD CONSTRAINT corpus_pkey PRIMARY KEY (corpus_id);


--
-- Name: correction_candidate correction_candidate_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.correction_candidate
    ADD CONSTRAINT correction_candidate_pkey PRIMARY KEY (candidate_id);


--
-- Name: correction_candidate correction_candidate_token_id_method_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.correction_candidate
    ADD CONSTRAINT correction_candidate_token_id_method_key UNIQUE (token_id, method);


--
-- Name: ocr_region ocr_region_ocr_run_id_region_index_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ocr_region
    ADD CONSTRAINT ocr_region_ocr_run_id_region_index_key UNIQUE (ocr_run_id, region_index);


--
-- Name: ocr_region ocr_region_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ocr_region
    ADD CONSTRAINT ocr_region_pkey PRIMARY KEY (region_id);


--
-- Name: ocr_run ocr_run_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ocr_run
    ADD CONSTRAINT ocr_run_pkey PRIMARY KEY (ocr_run_id);


--
-- Name: page page_corpus_page_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.page
    ADD CONSTRAINT page_corpus_page_number_key UNIQUE (corpus_page_number);


--
-- Name: page page_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.page
    ADD CONSTRAINT page_pkey PRIMARY KEY (page_id);


--
-- Name: page page_source_file_id_source_page_number_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.page
    ADD CONSTRAINT page_source_file_id_source_page_number_key UNIQUE (source_file_id, source_page_number);


--
-- Name: personality_entry personality_entry_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.personality_entry
    ADD CONSTRAINT personality_entry_pkey PRIMARY KEY (personality_entry_id);


--
-- Name: personality_entry personality_entry_report_number_unique; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.personality_entry
    ADD CONSTRAINT personality_entry_report_number_unique UNIQUE (report_id, entry_number);


--
-- Name: personality_entry_token personality_entry_token_member_unique; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.personality_entry_token
    ADD CONSTRAINT personality_entry_token_member_unique UNIQUE (personality_entry_id, token_id);


--
-- Name: personality_entry_token personality_entry_token_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.personality_entry_token
    ADD CONSTRAINT personality_entry_token_pkey PRIMARY KEY (personality_entry_id, position_in_entry);


--
-- Name: personality_entry_token personality_entry_token_single_owner_unique; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.personality_entry_token
    ADD CONSTRAINT personality_entry_token_single_owner_unique UNIQUE (token_id);


--
-- Name: qwen_vision_evidence qwen_vision_evidence_candidate_id_model_name_model_quantiza_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.qwen_vision_evidence
    ADD CONSTRAINT qwen_vision_evidence_candidate_id_model_name_model_quantiza_key UNIQUE (candidate_id, model_name, model_quantization);


--
-- Name: qwen_vision_evidence qwen_vision_evidence_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.qwen_vision_evidence
    ADD CONSTRAINT qwen_vision_evidence_pkey PRIMARY KEY (evidence_id);


--
-- Name: report report_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.report
    ADD CONSTRAINT report_pkey PRIMARY KEY (report_id);


--
-- Name: source_file source_file_corpus_id_file_sequence_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.source_file
    ADD CONSTRAINT source_file_corpus_id_file_sequence_key UNIQUE (corpus_id, file_sequence);


--
-- Name: source_file source_file_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.source_file
    ADD CONSTRAINT source_file_pkey PRIMARY KEY (source_file_id);


--
-- Name: source_file source_file_sha256_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.source_file
    ADD CONSTRAINT source_file_sha256_key UNIQUE (sha256);


--
-- Name: token_correction token_correction_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.token_correction
    ADD CONSTRAINT token_correction_pkey PRIMARY KEY (correction_id);


--
-- Name: token token_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.token
    ADD CONSTRAINT token_pkey PRIMARY KEY (token_id);


--
-- Name: token token_region_id_position_in_region_key; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.token
    ADD CONSTRAINT token_region_id_position_in_region_key UNIQUE (region_id, position_in_region);


--
-- Name: idx_correction_accepted; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_correction_accepted ON public.token_correction USING btree (token_id) WHERE (accepted = true);


--
-- Name: idx_correction_candidate_method; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_correction_candidate_method ON public.correction_candidate USING btree (method);


--
-- Name: idx_correction_candidate_token; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_correction_candidate_token ON public.correction_candidate USING btree (token_id);


--
-- Name: idx_correction_token; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_correction_token ON public.token_correction USING btree (token_id);


--
-- Name: idx_ocr_region_run; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_ocr_region_run ON public.ocr_region USING btree (ocr_run_id);


--
-- Name: idx_ocr_run_page; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_ocr_run_page ON public.ocr_run USING btree (page_id);


--
-- Name: idx_page_corpus_number; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_page_corpus_number ON public.page USING btree (corpus_page_number);


--
-- Name: idx_page_report; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_page_report ON public.page USING btree (report_id);


--
-- Name: idx_page_report_number; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_page_report_number ON public.page USING btree (report_id, report_page_number);


--
-- Name: idx_page_source_file; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_page_source_file ON public.page USING btree (source_file_id);


--
-- Name: idx_personality_entry_report_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_personality_entry_report_status ON public.personality_entry USING btree (report_id, review_status, entry_number);


--
-- Name: idx_personality_entry_token_token; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_personality_entry_token_token ON public.personality_entry_token USING btree (token_id);


--
-- Name: idx_report_corpus; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_report_corpus ON public.report USING btree (corpus_id);


--
-- Name: idx_report_ref; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_report_ref ON public.report USING btree (report_ref);


--
-- Name: idx_report_sequence; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_report_sequence ON public.report USING btree (corpus_id, report_sequence);


--
-- Name: idx_source_file_corpus; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_source_file_corpus ON public.source_file USING btree (corpus_id);


--
-- Name: idx_token_page_position; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_token_page_position ON public.token USING btree (position_in_page);


--
-- Name: idx_token_raw; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_token_raw ON public.token USING btree (raw_token);


--
-- Name: idx_token_region; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_token_region ON public.token USING btree (region_id);


--
-- Name: idx_token_type; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_token_type ON public.token USING btree (token_type);


--
-- Name: idx_vision_evidence_candidate; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_vision_evidence_candidate ON public.qwen_vision_evidence USING btree (candidate_id);


--
-- Name: correction_candidate correction_candidate_token_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.correction_candidate
    ADD CONSTRAINT correction_candidate_token_id_fkey FOREIGN KEY (token_id) REFERENCES public.token(token_id) ON DELETE CASCADE;


--
-- Name: ocr_region ocr_region_ocr_run_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ocr_region
    ADD CONSTRAINT ocr_region_ocr_run_id_fkey FOREIGN KEY (ocr_run_id) REFERENCES public.ocr_run(ocr_run_id) ON DELETE CASCADE;


--
-- Name: ocr_run ocr_run_page_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ocr_run
    ADD CONSTRAINT ocr_run_page_id_fkey FOREIGN KEY (page_id) REFERENCES public.page(page_id) ON DELETE CASCADE;


--
-- Name: page page_report_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.page
    ADD CONSTRAINT page_report_id_fkey FOREIGN KEY (report_id) REFERENCES public.report(report_id) ON DELETE SET NULL;


--
-- Name: page page_source_file_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.page
    ADD CONSTRAINT page_source_file_id_fkey FOREIGN KEY (source_file_id) REFERENCES public.source_file(source_file_id) ON DELETE CASCADE;


--
-- Name: personality_entry personality_entry_report_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.personality_entry
    ADD CONSTRAINT personality_entry_report_id_fkey FOREIGN KEY (report_id) REFERENCES public.report(report_id) ON DELETE CASCADE;


--
-- Name: personality_entry_token personality_entry_token_personality_entry_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.personality_entry_token
    ADD CONSTRAINT personality_entry_token_personality_entry_id_fkey FOREIGN KEY (personality_entry_id) REFERENCES public.personality_entry(personality_entry_id) ON DELETE CASCADE;


--
-- Name: personality_entry_token personality_entry_token_token_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.personality_entry_token
    ADD CONSTRAINT personality_entry_token_token_id_fkey FOREIGN KEY (token_id) REFERENCES public.token(token_id) ON DELETE RESTRICT;


--
-- Name: qwen_vision_evidence qwen_vision_evidence_candidate_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.qwen_vision_evidence
    ADD CONSTRAINT qwen_vision_evidence_candidate_id_fkey FOREIGN KEY (candidate_id) REFERENCES public.correction_candidate(candidate_id) ON DELETE CASCADE;


--
-- Name: report report_corpus_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.report
    ADD CONSTRAINT report_corpus_id_fkey FOREIGN KEY (corpus_id) REFERENCES public.corpus(corpus_id) ON DELETE CASCADE;


--
-- Name: source_file source_file_corpus_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.source_file
    ADD CONSTRAINT source_file_corpus_id_fkey FOREIGN KEY (corpus_id) REFERENCES public.corpus(corpus_id) ON DELETE CASCADE;


--
-- Name: token_correction token_correction_token_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.token_correction
    ADD CONSTRAINT token_correction_token_id_fkey FOREIGN KEY (token_id) REFERENCES public.token(token_id) ON DELETE CASCADE;


--
-- Name: token token_region_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.token
    ADD CONSTRAINT token_region_id_fkey FOREIGN KEY (region_id) REFERENCES public.ocr_region(region_id) ON DELETE CASCADE;


--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: pg_database_owner
--

GRANT ALL ON SCHEMA public TO digital_history;


--
-- Name: TABLE ocr_region; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.ocr_region TO digital_history;


--
-- Name: TABLE ocr_run; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.ocr_run TO digital_history;


--
-- Name: TABLE page; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.page TO digital_history;


--
-- Name: TABLE report; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.report TO digital_history;


--
-- Name: TABLE token; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.token TO digital_history;


--
-- Name: TABLE token_correction; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.token_correction TO digital_history;


--
-- Name: TABLE analytical_token; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.analytical_token TO digital_history;


--
-- Name: TABLE corpus; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.corpus TO digital_history;


--
-- Name: SEQUENCE corpus_corpus_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.corpus_corpus_id_seq TO digital_history;


--
-- Name: TABLE correction_candidate; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.correction_candidate TO digital_history;


--
-- Name: SEQUENCE correction_candidate_candidate_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.correction_candidate_candidate_id_seq TO digital_history;


--
-- Name: SEQUENCE ocr_region_region_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.ocr_region_region_id_seq TO digital_history;


--
-- Name: SEQUENCE ocr_run_ocr_run_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.ocr_run_ocr_run_id_seq TO digital_history;


--
-- Name: SEQUENCE page_page_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.page_page_id_seq TO digital_history;


--
-- Name: TABLE personality_entry; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.personality_entry TO digital_history;


--
-- Name: SEQUENCE personality_entry_personality_entry_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.personality_entry_personality_entry_id_seq TO digital_history;


--
-- Name: TABLE personality_entry_token; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.personality_entry_token TO digital_history;


--
-- Name: TABLE qwen_vision_evidence; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.qwen_vision_evidence TO digital_history;


--
-- Name: SEQUENCE qwen_vision_evidence_evidence_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.qwen_vision_evidence_evidence_id_seq TO digital_history;


--
-- Name: SEQUENCE report_report_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.report_report_id_seq TO digital_history;


--
-- Name: TABLE source_file; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE public.source_file TO digital_history;


--
-- Name: SEQUENCE source_file_source_file_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.source_file_source_file_id_seq TO digital_history;


--
-- Name: SEQUENCE token_correction_correction_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.token_correction_correction_id_seq TO digital_history;


--
-- Name: SEQUENCE token_token_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT ALL ON SEQUENCE public.token_token_id_seq TO digital_history;


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT ALL ON SEQUENCES TO digital_history;


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: postgres
--

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO digital_history;


--
-- PostgreSQL database dump complete
--

\unrestrict Tf8Be4Z5dCU3kc0WTDfQ4xDRJx4ecQHRjkkPWIESYmnWBnmdgZBjwbFnvjpPR5K

