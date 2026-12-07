USE enrolliq;

-- Record counts
SELECT 'counsellors' AS table_name, COUNT(*) AS total_records FROM counsellors
UNION ALL SELECT 'courses', COUNT(*) FROM courses
UNION ALL SELECT 'leads', COUNT(*) FROM leads
UNION ALL SELECT 'enrolments', COUNT(*) FROM enrolments
UNION ALL SELECT 'sales_targets', COUNT(*) FROM sales_targets;

-- Status distribution
SELECT lead_status, COUNT(*) AS total_leads
FROM leads GROUP BY lead_status;

-- Revenue and payments
SELECT SUM(course_fee - discount_amount) AS booked_revenue,
       SUM(amount_paid) AS collected_revenue,
       SUM(course_fee - discount_amount - amount_paid) AS outstanding_amount
FROM enrolments;

-- Should return 0: inconsistent enrolment status or dates
SELECT COUNT(*) AS invalid_records
FROM leads l LEFT JOIN enrolments e ON e.lead_id = l.lead_id
WHERE (l.lead_status = 'Enrolled' AND e.lead_id IS NULL)
   OR (l.lead_status <> 'Enrolled' AND e.lead_id IS NOT NULL)
   OR e.enrolment_date < l.lead_date;

-- Should return 0: inconsistent follow-up dates or assignment dates
SELECT COUNT(*) AS invalid_leads
FROM leads l JOIN counsellors c ON l.counsellor_id = c.counsellor_id
WHERE l.lead_date < c.joining_date
   OR l.last_contact_date < l.lead_date
   OR l.next_followup_date < COALESCE(l.last_contact_date, l.lead_date);

-- Conversion rate
SELECT ROUND(100.0 * (SELECT COUNT(*) FROM enrolments) /
             NULLIF((SELECT COUNT(*) FROM leads),0), 2) AS conversion_rate;
