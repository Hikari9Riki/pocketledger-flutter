PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS semester (
    semester_id INTEGER PRIMARY KEY,
    semester_name TEXT NOT NULL,
    start_date TEXT NOT NULL,
    end_date TEXT NOT NULL,
    duration_weeks INTEGER NOT NULL DEFAULT 14 CHECK(duration_weeks = 14),
    rollover_sen INTEGER NOT NULL DEFAULT 0 CHECK(rollover_sen >= 0),
    previous_semester_id INTEGER UNIQUE REFERENCES semester(semester_id),
    status TEXT NOT NULL DEFAULT 'open' CHECK(status IN ('open', 'closed')),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK(date(start_date) IS NOT NULL AND date(end_date) IS NOT NULL),
    CHECK(end_date = date(start_date, '+97 days'))
);

CREATE TABLE IF NOT EXISTS budget_category (
    category_id INTEGER PRIMARY KEY,
    semester_id INTEGER NOT NULL REFERENCES semester(semester_id),
    category_name TEXT NOT NULL,
    planned_sen INTEGER NOT NULL CHECK(planned_sen >= 0),
    UNIQUE(semester_id, category_name),
    UNIQUE(semester_id, category_id)
);

CREATE TABLE IF NOT EXISTS funding_aid (
    funding_id INTEGER PRIMARY KEY,
    semester_id INTEGER NOT NULL REFERENCES semester(semester_id),
    parent_funding_id INTEGER REFERENCES funding_aid(funding_id),
    source_type TEXT NOT NULL,
    source_name TEXT NOT NULL,
    amount_sen INTEGER NOT NULL CHECK(amount_sen > 0),
    status TEXT NOT NULL CHECK(status IN ('pending', 'received')),
    expected_date TEXT,
    received_date TEXT,
    request_id TEXT NOT NULL UNIQUE,
    memo TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK(
        (status = 'pending' AND received_date IS NULL)
        OR (status = 'received' AND received_date IS NOT NULL)
    )
);

CREATE TABLE IF NOT EXISTS receipt_document (
    receipt_id INTEGER PRIMARY KEY,
    public_id TEXT NOT NULL UNIQUE,
    file_path TEXT NOT NULL,
    original_filename TEXT NOT NULL,
    media_type TEXT NOT NULL,
    page_count INTEGER NOT NULL DEFAULT 1 CHECK(page_count >= 1),
    file_hash TEXT NOT NULL UNIQUE,
    raw_ocr_json TEXT,
    draft_json TEXT,
    confirmed_json TEXT,
    draft_revision INTEGER NOT NULL DEFAULT 1 CHECK(draft_revision >= 1),
    confidence_flag INTEGER NOT NULL DEFAULT 1 CHECK(confidence_flag IN (0, 1)),
    status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft', 'confirmed', 'discarded')),
    uploaded_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS expense_transaction (
    transaction_id INTEGER PRIMARY KEY,
    revision INTEGER NOT NULL DEFAULT 1 CHECK(revision >= 1),
    semester_id INTEGER NOT NULL REFERENCES semester(semester_id),
    category_id INTEGER NOT NULL,
    receipt_id INTEGER UNIQUE REFERENCES receipt_document(receipt_id),
    merchant_name TEXT NOT NULL,
    transaction_date TEXT NOT NULL,
    transaction_time TEXT,
    invoice_id TEXT,
    invoice_key TEXT,
    total_sen INTEGER NOT NULL CHECK(total_sen > 0),
    currency TEXT NOT NULL DEFAULT 'MYR' CHECK(currency = 'MYR'),
    entry_source TEXT NOT NULL CHECK(entry_source IN ('scan', 'manual')),
    duplicate_hash TEXT NOT NULL,
    confirmed_identity TEXT NOT NULL UNIQUE,
    duplicate_resolution_reason TEXT,
    request_id TEXT NOT NULL UNIQUE,
    memo TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (semester_id, category_id)
        REFERENCES budget_category(semester_id, category_id),
    CHECK(entry_source = 'manual' OR receipt_id IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS operation_log (
    operation_scope TEXT NOT NULL,
    request_id TEXT NOT NULL,
    payload_hash TEXT NOT NULL,
    result_json TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (operation_scope, request_id)
);

CREATE INDEX IF NOT EXISTS idx_expense_date
    ON expense_transaction(semester_id, transaction_date);
CREATE INDEX IF NOT EXISTS idx_expense_category
    ON expense_transaction(semester_id, category_id);
CREATE INDEX IF NOT EXISTS idx_expense_hash
    ON expense_transaction(duplicate_hash);
CREATE INDEX IF NOT EXISTS idx_expense_invoice
    ON expense_transaction(invoice_key);
CREATE INDEX IF NOT EXISTS idx_funding_status
    ON funding_aid(semester_id, status, received_date);
