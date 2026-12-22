CREATE UNIQUE INDEX idx_transaction_semester
    ON expense_transaction (semester_id, transaction_id);

CREATE TABLE expense_allocation (
    semester_id INTEGER NOT NULL,
    transaction_id INTEGER NOT NULL,
    category_id INTEGER NOT NULL,
    amount_sen INTEGER NOT NULL CHECK (amount_sen >= 0),
    PRIMARY KEY (transaction_id, category_id),
    FOREIGN KEY (semester_id, transaction_id)
        REFERENCES expense_transaction(semester_id, transaction_id) ON DELETE CASCADE,
    FOREIGN KEY (semester_id, category_id)
        REFERENCES budget_category(semester_id, category_id)
);

CREATE INDEX idx_allocation_category
    ON expense_allocation (semester_id, category_id);

INSERT INTO expense_allocation (semester_id, transaction_id, category_id, amount_sen)
    SELECT semester_id, transaction_id, category_id, total_sen
    FROM expense_transaction;
