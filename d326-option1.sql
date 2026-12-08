-- D326 Task 1 — Option 1: Rental Revenue by Film Category
-- DRAFT — not yet run in Labs on Demand. Verify column names in the lab first.
-- PostgreSQL / DVD Rental (Pagila) schema assumed.
-- Run in order: B, C, D, E, F.

-- ============================================================
-- B. User-defined function: transform return_date to plain language
-- ============================================================
CREATE OR REPLACE FUNCTION get_return_status(p_return_date TIMESTAMP)
RETURNS VARCHAR(15)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_return_date IS NULL THEN
        RETURN 'Not Returned';
    ELSE
        RETURN 'Returned';
    END IF;
END;
$$;

-- Test (run in lab):
-- SELECT get_return_status(NULL);            -- expect 'Not Returned'
-- SELECT get_return_status('2025-05-27 10:00:00'); -- expect 'Returned'


-- ============================================================
-- C. Create the detailed and summary tables
-- ============================================================
DROP TABLE IF EXISTS detailed_category_revenue;
DROP TABLE IF EXISTS summary_category_revenue;

CREATE TABLE detailed_category_revenue (
    rental_id INT,
    payment_id INT,
    rental_date TIMESTAMP,
    payment_date TIMESTAMP,
    customer_id INT,
    customer_name VARCHAR(100),
    film_title VARCHAR(255),
    category_name VARCHAR(50),
    rental_amount NUMERIC(5,2),
    return_status VARCHAR(15),
    film_rating VARCHAR(10)
);

CREATE TABLE summary_category_revenue (
    category_name VARCHAR(50) PRIMARY KEY,
    total_rentals INT,
    total_revenue NUMERIC(10,2),
    average_rental_amount NUMERIC(5,2)
);


-- ============================================================
-- D. Raw data extraction for the detailed table
-- ============================================================
-- Use this SELECT inside the procedure in Part F.
-- It is also the query to run once manually to populate the detailed table.
SELECT
    r.rental_id,
    p.payment_id,
    r.rental_date,
    p.payment_date,
    r.customer_id,
    c.first_name || ' ' || c.last_name AS customer_name,
    f.title AS film_title,
    cat.name AS category_name,
    p.amount AS rental_amount,
    get_return_status(r.return_date) AS return_status,
    f.rating::TEXT AS film_rating
FROM rental r
JOIN inventory i
    ON r.inventory_id = i.inventory_id
JOIN film f
    ON i.film_id = f.film_id
JOIN film_category fc
    ON f.film_id = fc.film_id
JOIN category cat
    ON fc.category_id = cat.category_id
JOIN payment p
    ON p.rental_id = r.rental_id
JOIN customer c
    ON r.customer_id = c.customer_id
ORDER BY cat.name, r.rental_date;


-- ============================================================
-- E. Trigger: update the summary table when a row is added to the detailed table
-- ============================================================
CREATE OR REPLACE FUNCTION update_summary_category_revenue()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO summary_category_revenue (
        category_name, total_rentals, total_revenue, average_rental_amount
    )
    VALUES (
        NEW.category_name, 1, NEW.rental_amount, NEW.rental_amount
    )
    ON CONFLICT (category_name)
    DO UPDATE SET
        total_rentals = summary_category_revenue.total_rentals + 1,
        total_revenue = summary_category_revenue.total_revenue + EXCLUDED.total_revenue,
        average_rental_amount =
            (summary_category_revenue.total_revenue + EXCLUDED.total_revenue)
            / (summary_category_revenue.total_rentals + 1);
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_update_summary_category_revenue
    ON detailed_category_revenue;

CREATE TRIGGER trg_update_summary_category_revenue
AFTER INSERT ON detailed_category_revenue
FOR EACH ROW
EXECUTE FUNCTION update_summary_category_revenue();

-- Test in lab (after C + D load, or on an empty detailed table):
-- INSERT INTO detailed_category_revenue VALUES
--   (999999, 999999, NOW(), NOW(), 1, 'Test Customer', 'Test Film', 'Action', 4.99, 'Returned', 'PG');
-- SELECT * FROM summary_category_revenue WHERE category_name = 'Action';
-- Then delete the test row from both tables before the final load, or re-run the procedure in F.


-- ============================================================
-- F. Stored procedure: refresh both tables
-- Clears both, re-runs the Part D extraction into the detailed table.
-- The trigger in Part E repopulates the summary during that insert,
-- so both tables are refreshed and cannot drift apart.
-- Do NOT add a separate summary INSERT here — the trigger would double-count.
-- ============================================================
CREATE OR REPLACE PROCEDURE refresh_category_revenue()
LANGUAGE plpgsql
AS $$
BEGIN
    TRUNCATE TABLE detailed_category_revenue, summary_category_revenue;

    INSERT INTO detailed_category_revenue (
        rental_id, payment_id, rental_date, payment_date,
        customer_id, customer_name, film_title, category_name,
        rental_amount, return_status, film_rating
    )
    SELECT
        r.rental_id,
        p.payment_id,
        r.rental_date,
        p.payment_date,
        r.customer_id,
        c.first_name || ' ' || c.last_name,
        f.title,
        cat.name,
        p.amount,
        get_return_status(r.return_date),
        f.rating::TEXT
    FROM rental r
    JOIN inventory i
        ON r.inventory_id = i.inventory_id
    JOIN film f
        ON i.film_id = f.film_id
    JOIN film_category fc
        ON f.film_id = fc.film_id
    JOIN category cat
        ON fc.category_id = cat.category_id
    JOIN payment p
        ON p.rental_id = r.rental_id
    JOIN customer c
        ON r.customer_id = c.customer_id;
END;
$$;

-- Run it in the lab with:
-- CALL refresh_category_revenue();
-- SELECT COUNT(*) FROM detailed_category_revenue;
-- SELECT * FROM summary_category_revenue ORDER BY total_revenue DESC;

-- ============================================================
-- F1. Job scheduling tool: pgAgent
-- pgAgent is the job scheduler for PostgreSQL.
-- Schedule CALL refresh_category_revenue(); as a daily pgAgent job,
-- e.g. 02:00 every day, so the report is fresh before the stores open.
-- Alternative if pgAgent is unavailable in the lab: a cron job running
-- psql -c "CALL refresh_category_revenue();" — pgAgent is the primary answer.
-- ============================================================
