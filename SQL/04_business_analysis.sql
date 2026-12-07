-- EnrollIQ | Phase 04: SQL Business Analysis
-- MySQL 8.0+ | Read-only analysis | INR | Snapshot: 2026-11-30
-- Run after Phase 02 import and verification. No data is modified.
-- Current lead statuses and cumulative payments are snapshot data, not event history.
USE enrolliq;
SET @as_of_date = '2026-11-30';

-- 01. Executive KPI summary (whole dataset)
SELECT l.total_leads, e.total_enrolments,
       ROUND(100.0 * e.total_enrolments / NULLIF(l.total_leads,0),2) AS conversion_pct,
       e.gross_revenue, e.total_discount, e.net_booked_revenue,
       e.collected_amount, e.outstanding_amount,
       ROUND(e.net_booked_revenue / NULLIF(e.total_enrolments,0),2) AS avg_enrolment_value,
       ROUND(100.0 * e.collected_amount / NULLIF(e.net_booked_revenue,0),2) AS collection_pct
FROM (SELECT COUNT(*) AS total_leads FROM leads) l
CROSS JOIN (
    SELECT COUNT(*) AS total_enrolments, SUM(course_fee) AS gross_revenue,
           SUM(discount_amount) AS total_discount,
           SUM(course_fee-discount_amount) AS net_booked_revenue,
           SUM(amount_paid) AS collected_amount,
           SUM(course_fee-discount_amount-amount_paid) AS outstanding_amount
    FROM enrolments
) e;

-- 02. Current lead status distribution (not a historical conversion funnel)
SELECT lead_status, COUNT(*) AS total_leads,
       ROUND(100.0 * COUNT(*) / NULLIF((SELECT COUNT(*) FROM leads),0),2) AS share_pct
FROM leads GROUP BY lead_status ORDER BY total_leads DESC, lead_status;

-- 03. Monthly lead generation
SELECT DATE_FORMAT(lead_date,'%Y-%m') AS lead_month, COUNT(*) AS total_leads
FROM leads GROUP BY DATE_FORMAT(lead_date,'%Y-%m') ORDER BY lead_month;

-- 04. Marketing channel performance: lead cohort conversion and booked revenue
SELECT l.lead_source, COUNT(l.lead_id) AS total_leads, COUNT(e.enrolment_id) AS enrolments,
       ROUND(100.0 * COUNT(e.enrolment_id)/NULLIF(COUNT(l.lead_id),0),2) AS conversion_pct,
       COALESCE(SUM(e.course_fee-e.discount_amount),0) AS net_booked_revenue
FROM leads l LEFT JOIN enrolments e ON e.lead_id=l.lead_id
GROUP BY l.lead_source ORDER BY conversion_pct DESC, l.lead_source;

-- 05. City-wise sales performance (student city, not staff branch)
SELECT l.city, COUNT(l.lead_id) AS total_leads, COUNT(e.enrolment_id) AS enrolments,
       ROUND(100.0*COUNT(e.enrolment_id)/NULLIF(COUNT(l.lead_id),0),2) AS conversion_pct,
       COALESCE(SUM(e.course_fee-e.discount_amount),0) AS net_booked_revenue
FROM leads l LEFT JOIN enrolments e ON e.lead_id=l.lead_id
GROUP BY l.city ORDER BY net_booked_revenue DESC;

-- 06. Course demand and conversion (include courses with zero leads)
SELECT c.course_id,c.course_name,COUNT(l.lead_id) AS enquiries,
       COUNT(e.enrolment_id) AS enrolments,
       ROUND(100.0*COUNT(e.enrolment_id)/NULLIF(COUNT(l.lead_id),0),2) AS conversion_pct,
       COALESCE(SUM(e.course_fee-e.discount_amount),0) AS net_booked_revenue
FROM courses c LEFT JOIN leads l ON l.course_id=c.course_id
LEFT JOIN enrolments e ON e.lead_id=l.lead_id
GROUP BY c.course_id,c.course_name ORDER BY enquiries DESC;

-- 07. Lost lead rates by marketing channel (reason for loss is not stored)
SELECT lead_source, COUNT(*) AS total_leads,
       SUM(CASE WHEN lead_status='Lost' THEN 1 ELSE 0 END) AS lost_leads,
       ROUND(100.0*SUM(CASE WHEN lead_status='Lost' THEN 1 ELSE 0 END)/COUNT(*),2) AS lost_pct
FROM leads GROUP BY lead_source ORDER BY lost_pct DESC;

-- 08. Lead-month cohort conversion (as of snapshot, newer cohorts are immature)
SELECT DATE_FORMAT(l.lead_date,'%Y-%m') AS lead_month,
       COUNT(l.lead_id) AS total_leads, COUNT(e.enrolment_id) AS converted_leads,
       ROUND(100.0*COUNT(e.enrolment_id)/NULLIF(COUNT(l.lead_id),0),2) AS conversion_pct
FROM leads l LEFT JOIN enrolments e ON e.lead_id=l.lead_id
GROUP BY DATE_FORMAT(l.lead_date,'%Y-%m') ORDER BY lead_month;

-- 09. Monthly enrolments and booked revenue (by admission date)
SELECT DATE_FORMAT(enrolment_date,'%Y-%m') AS enrolment_month, COUNT(*) AS enrolments,
       SUM(course_fee-discount_amount) AS net_booked_revenue
FROM enrolments GROUP BY DATE_FORMAT(enrolment_date,'%Y-%m') ORDER BY enrolment_month;

-- 10. Average days from lead to enrolment by course (converted leads only)
SELECT c.course_id,c.course_name,COUNT(*) AS enrolments,
       ROUND(AVG(DATEDIFF(e.enrolment_date,l.lead_date)),2) AS avg_days_to_enrol
FROM enrolments e JOIN leads l ON l.lead_id=e.lead_id
JOIN courses c ON c.course_id=l.course_id
GROUP BY c.course_id,c.course_name ORDER BY avg_days_to_enrol;

-- 11. Month-on-month booked revenue growth; target months provide month spine
WITH months AS (
    SELECT DISTINCT DATE_FORMAT(target_month,'%Y-%m') AS sales_month FROM sales_targets
), actuals AS (
    SELECT DATE_FORMAT(enrolment_date,'%Y-%m') AS sales_month,
           SUM(course_fee-discount_amount) AS revenue FROM enrolments
    GROUP BY DATE_FORMAT(enrolment_date,'%Y-%m')
), monthly AS (
    SELECT m.sales_month,COALESCE(a.revenue,0) AS revenue
    FROM months m LEFT JOIN actuals a ON a.sales_month=m.sales_month
), comparison AS (
    SELECT sales_month,revenue,LAG(revenue) OVER (ORDER BY sales_month) AS previous_revenue FROM monthly
)
SELECT sales_month,revenue,previous_revenue,
       ROUND(100.0*(revenue-previous_revenue)/NULLIF(previous_revenue,0),2) AS mom_growth_pct
FROM comparison ORDER BY sales_month;

-- 12. Running total of net booked revenue (not cash receipts)
WITH monthly AS (
    SELECT DATE_FORMAT(enrolment_date,'%Y-%m') AS sales_month,
           SUM(course_fee-discount_amount) AS revenue
    FROM enrolments GROUP BY DATE_FORMAT(enrolment_date,'%Y-%m')
)
SELECT sales_month,revenue,
       SUM(revenue) OVER (ORDER BY sales_month ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS cumulative_revenue
FROM monthly ORDER BY sales_month;

-- 13. Course-wise revenue, discounts, and outstanding amounts
SELECT c.course_id,c.course_name,COUNT(e.enrolment_id) AS enrolments,
       SUM(e.course_fee) AS gross_revenue, SUM(e.discount_amount) AS discounts,
       SUM(e.course_fee-e.discount_amount) AS net_booked_revenue,
       SUM(e.amount_paid) AS collected_amount,
       SUM(e.course_fee-e.discount_amount-e.amount_paid) AS outstanding_amount
FROM enrolments e JOIN leads l ON l.lead_id=e.lead_id JOIN courses c ON c.course_id=l.course_id
GROUP BY c.course_id,c.course_name ORDER BY net_booked_revenue DESC;

-- 14. Revenue contribution by course (percentage of total booked revenue)
WITH course_sales AS (
    SELECT c.course_id,c.course_name,SUM(e.course_fee-e.discount_amount) AS revenue
    FROM courses c JOIN leads l ON l.course_id=c.course_id JOIN enrolments e ON e.lead_id=l.lead_id
    GROUP BY c.course_id,c.course_name
)
SELECT course_name,revenue,ROUND(100.0*revenue/NULLIF(SUM(revenue) OVER (),0),2) AS contribution_pct
FROM course_sales ORDER BY revenue DESC;

-- 15. Discount bands and booked revenue (enrolled records only; cannot infer impact on conversion)
WITH bands AS (
    SELECT CASE WHEN discount_amount=0 THEN 'No discount'
                WHEN discount_amount*100/course_fee<=5 THEN 'Up to 5%'
                WHEN discount_amount*100/course_fee<=10 THEN '5-10%'
                WHEN discount_amount*100/course_fee<=15 THEN '10-15%'
                ELSE 'Above 15%' END AS discount_band,
           course_fee,discount_amount
    FROM enrolments
)
SELECT discount_band,COUNT(*) AS enrolments,SUM(discount_amount) AS total_discount,
       SUM(course_fee-discount_amount) AS net_booked_revenue,
       ROUND(AVG(course_fee-discount_amount),2) AS avg_net_fee
FROM bands GROUP BY discount_band ORDER BY MIN(discount_amount*100/course_fee);

-- 16. Payment status summary (cumulative amount paid as of snapshot)
WITH payments AS (
    SELECT CASE WHEN amount_paid=course_fee-discount_amount THEN 'Fully Paid'
                WHEN amount_paid=0 THEN 'Unpaid' ELSE 'Partially Paid' END AS payment_status,
           course_fee-discount_amount AS booked,amount_paid
    FROM enrolments
)
SELECT payment_status,COUNT(*) AS enrolments,SUM(booked) AS net_booked_revenue,
       SUM(amount_paid) AS collected_amount,SUM(booked-amount_paid) AS outstanding_amount
FROM payments GROUP BY payment_status ORDER BY outstanding_amount DESC;

-- 17. Payment method summary (one method label per enrolment, not payment transactions)
SELECT payment_method,COUNT(*) AS enrolments,SUM(amount_paid) AS collected_amount,
       SUM(course_fee-discount_amount-amount_paid) AS outstanding_amount
FROM enrolments GROUP BY payment_method ORDER BY collected_amount DESC;

-- 18. Counsellor performance (lifetime snapshot)
SELECT c.counsellor_id,c.counsellor_name,c.city AS branch_city,
       COUNT(l.lead_id) AS assigned_leads,COUNT(e.enrolment_id) AS enrolments,
       ROUND(100.0*COUNT(e.enrolment_id)/NULLIF(COUNT(l.lead_id),0),2) AS conversion_pct,
       COALESCE(SUM(e.course_fee-e.discount_amount),0) AS net_booked_revenue
FROM counsellors c LEFT JOIN leads l ON l.counsellor_id=c.counsellor_id
LEFT JOIN enrolments e ON e.lead_id=l.lead_id
GROUP BY c.counsellor_id,c.counsellor_name,c.city ORDER BY net_booked_revenue DESC;

-- 19. Top two revenue ranks within each branch (ties may return more than two)
WITH staff_sales AS (
    SELECT c.counsellor_id,c.counsellor_name,c.city AS branch_city,
           COALESCE(SUM(e.course_fee-e.discount_amount),0) AS revenue
    FROM counsellors c LEFT JOIN leads l ON l.counsellor_id=c.counsellor_id
    LEFT JOIN enrolments e ON e.lead_id=l.lead_id
    GROUP BY c.counsellor_id,c.counsellor_name,c.city
), ranked AS (
    SELECT staff_sales.*,DENSE_RANK() OVER (PARTITION BY branch_city ORDER BY revenue DESC) AS branch_rank
    FROM staff_sales
)
SELECT * FROM ranked WHERE branch_rank<=2 ORDER BY branch_city,branch_rank,counsellor_id;

-- 20. Counsellors with above-average conversion among staff with at least 50 leads
WITH staff_rates AS (
    SELECT c.counsellor_id,c.counsellor_name,COUNT(l.lead_id) AS leads_count,
           COUNT(e.enrolment_id) AS enrolments,
           100.0*COUNT(e.enrolment_id)/NULLIF(COUNT(l.lead_id),0) AS conversion_pct
    FROM counsellors c JOIN leads l ON l.counsellor_id=c.counsellor_id
    LEFT JOIN enrolments e ON e.lead_id=l.lead_id
    GROUP BY c.counsellor_id,c.counsellor_name HAVING COUNT(l.lead_id)>=50
)
SELECT counsellor_id,counsellor_name,leads_count,enrolments,ROUND(conversion_pct,2) AS conversion_pct
FROM staff_rates WHERE conversion_pct>(SELECT AVG(conversion_pct) FROM staff_rates)
ORDER BY conversion_pct DESC;

-- 21. Monthly target achievement at counsellor-month grain (no duplicated targets)
WITH actuals AS (
    SELECT l.counsellor_id,DATE_FORMAT(e.enrolment_date,'%Y-%m') AS sales_month,
           COUNT(*) AS actual_enrolments,SUM(e.course_fee-e.discount_amount) AS actual_revenue
    FROM enrolments e JOIN leads l ON l.lead_id=e.lead_id
    GROUP BY l.counsellor_id,DATE_FORMAT(e.enrolment_date,'%Y-%m')
)
SELECT c.counsellor_id,c.counsellor_name,t.target_month,t.enrolment_target,
       COALESCE(a.actual_enrolments,0) AS actual_enrolments,
       ROUND(100.0*COALESCE(a.actual_enrolments,0)/NULLIF(t.enrolment_target,0),2) AS enrolment_achievement_pct,
       t.revenue_target,COALESCE(a.actual_revenue,0) AS actual_revenue,
       ROUND(100.0*COALESCE(a.actual_revenue,0)/NULLIF(t.revenue_target,0),2) AS revenue_achievement_pct,
       CASE WHEN COALESCE(a.actual_revenue,0)>=t.revenue_target THEN 'Achieved' ELSE 'Below Target' END AS revenue_target_status
FROM sales_targets t JOIN counsellors c ON c.counsellor_id=t.counsellor_id
LEFT JOIN actuals a ON a.counsellor_id=t.counsellor_id AND a.sales_month=DATE_FORMAT(t.target_month,'%Y-%m')
ORDER BY t.target_month,c.counsellor_id;

-- 22. Organization-wide monthly target achievement
WITH targets AS (
    SELECT DATE_FORMAT(target_month,'%Y-%m') AS sales_month,SUM(enrolment_target) AS enrolment_target,
           SUM(revenue_target) AS revenue_target
    FROM sales_targets GROUP BY DATE_FORMAT(target_month,'%Y-%m')
), actuals AS (
    SELECT DATE_FORMAT(enrolment_date,'%Y-%m') AS sales_month,COUNT(*) AS actual_enrolments,
           SUM(course_fee-discount_amount) AS actual_revenue
    FROM enrolments GROUP BY DATE_FORMAT(enrolment_date,'%Y-%m')
)
SELECT t.sales_month,t.enrolment_target,COALESCE(a.actual_enrolments,0) AS actual_enrolments,
       ROUND(100.0*COALESCE(a.actual_enrolments,0)/NULLIF(t.enrolment_target,0),2) AS enrolment_achievement_pct,
       t.revenue_target,COALESCE(a.actual_revenue,0) AS actual_revenue,
       ROUND(100.0*COALESCE(a.actual_revenue,0)/NULLIF(t.revenue_target,0),2) AS revenue_achievement_pct,
       COALESCE(a.actual_revenue,0)-t.revenue_target AS revenue_variance
FROM targets t LEFT JOIN actuals a ON a.sales_month=t.sales_month ORDER BY t.sales_month;

-- 23. Consistency of counsellors meeting monthly revenue targets
WITH actuals AS (
    SELECT l.counsellor_id,DATE_FORMAT(e.enrolment_date,'%Y-%m') AS sales_month,
           SUM(e.course_fee-e.discount_amount) AS actual_revenue
    FROM enrolments e JOIN leads l ON l.lead_id=e.lead_id
    GROUP BY l.counsellor_id,DATE_FORMAT(e.enrolment_date,'%Y-%m')
)
SELECT c.counsellor_id,c.counsellor_name,COUNT(*) AS months_with_target,
       SUM(CASE WHEN COALESCE(a.actual_revenue,0)>=t.revenue_target THEN 1 ELSE 0 END) AS months_achieved,
       ROUND(100.0*SUM(CASE WHEN COALESCE(a.actual_revenue,0)>=t.revenue_target THEN 1 ELSE 0 END)/COUNT(*),2) AS consistency_pct,
       SUM(t.revenue_target) AS total_target,COALESCE(SUM(a.actual_revenue),0) AS actual_revenue
FROM sales_targets t JOIN counsellors c ON c.counsellor_id=t.counsellor_id
LEFT JOIN actuals a ON a.counsellor_id=t.counsellor_id AND a.sales_month=DATE_FORMAT(t.target_month,'%Y-%m')
GROUP BY c.counsellor_id,c.counsellor_name ORDER BY consistency_pct DESC,actual_revenue DESC;

-- 24. Overdue follow-up action list (active leads only)
SELECT l.lead_id,l.student_name,l.city,l.lead_status,c.counsellor_name,
       l.next_followup_date,DATEDIFF(@as_of_date,l.next_followup_date) AS overdue_days
FROM leads l JOIN counsellors c ON c.counsellor_id=l.counsellor_id
WHERE l.lead_status IN ('New','Contacted','Qualified','Negotiation')
  AND l.next_followup_date < @as_of_date
ORDER BY overdue_days DESC,l.lead_id;

-- 25. Follow-up workload by counsellor; overdue, due today, upcoming, unscheduled
SELECT c.counsellor_id,c.counsellor_name,COUNT(l.lead_id) AS active_leads,
       SUM(CASE WHEN l.next_followup_date<@as_of_date THEN 1 ELSE 0 END) AS overdue,
       SUM(CASE WHEN l.next_followup_date=@as_of_date THEN 1 ELSE 0 END) AS due_today,
       SUM(CASE WHEN l.next_followup_date>@as_of_date THEN 1 ELSE 0 END) AS upcoming,
       SUM(CASE WHEN l.lead_id IS NOT NULL AND l.next_followup_date IS NULL THEN 1 ELSE 0 END) AS unscheduled
FROM counsellors c LEFT JOIN leads l ON l.counsellor_id=c.counsellor_id
AND l.lead_status IN ('New','Contacted','Qualified','Negotiation')
GROUP BY c.counsellor_id,c.counsellor_name ORDER BY overdue DESC,c.counsellor_id;

-- 26. Overdue payment action list (outstanding balance with passed due date)
SELECT e.enrolment_id,l.student_name,c.course_name,e.payment_due_date,
       e.course_fee-e.discount_amount-e.amount_paid AS outstanding_amount,
       DATEDIFF(@as_of_date,e.payment_due_date) AS overdue_days
FROM enrolments e JOIN leads l ON l.lead_id=e.lead_id JOIN courses c ON c.course_id=l.course_id
WHERE e.payment_due_date<@as_of_date AND e.course_fee-e.discount_amount-e.amount_paid>0
ORDER BY overdue_days DESC,outstanding_amount DESC,e.enrolment_id;

-- 27. Outstanding payment ageing (includes balances not yet due or without due date)
WITH balances AS (
    SELECT course_fee-discount_amount-amount_paid AS outstanding,
           CASE WHEN payment_due_date IS NULL THEN 'No due date'
                WHEN payment_due_date>=@as_of_date THEN 'Not overdue'
                WHEN DATEDIFF(@as_of_date,payment_due_date)<=30 THEN '1-30 days'
                WHEN DATEDIFF(@as_of_date,payment_due_date)<=60 THEN '31-60 days'
                WHEN DATEDIFF(@as_of_date,payment_due_date)<=90 THEN '61-90 days'
                ELSE '90+ days' END AS ageing_bucket
    FROM enrolments WHERE course_fee-discount_amount-amount_paid>0
)
SELECT ageing_bucket,COUNT(*) AS enrolments,SUM(outstanding) AS outstanding_amount
FROM balances GROUP BY ageing_bucket ORDER BY outstanding_amount DESC;

-- 28. Indian financial-year booked revenue (April-March; edge years are partial)
WITH fy_sales AS (
    SELECT CASE WHEN MONTH(enrolment_date)>=4 THEN YEAR(enrolment_date)
                ELSE YEAR(enrolment_date)-1 END AS fy_start_year,
           course_fee-discount_amount AS booked,amount_paid
    FROM enrolments
)
SELECT CONCAT(fy_start_year,'-',fy_start_year+1) AS financial_year,
       COUNT(*) AS enrolments,SUM(booked) AS net_booked_revenue,
       SUM(amount_paid) AS collected_to_snapshot_for_cohort,
       SUM(booked-amount_paid) AS outstanding_as_of_snapshot
FROM fy_sales GROUP BY fy_start_year ORDER BY fy_start_year;

-- 29. Overall targets vs actuals (aggregate independently to avoid fan-out)
SELECT a.actual_enrolments,t.enrolment_target,
       ROUND(100.0*a.actual_enrolments/NULLIF(t.enrolment_target,0),2) AS enrolment_achievement_pct,
       a.actual_revenue,t.revenue_target,
       ROUND(100.0*a.actual_revenue/NULLIF(t.revenue_target,0),2) AS revenue_achievement_pct,
       a.actual_revenue-t.revenue_target AS revenue_variance
FROM (SELECT COUNT(*) AS actual_enrolments,SUM(course_fee-discount_amount) AS actual_revenue FROM enrolments) a
CROSS JOIN (SELECT SUM(enrolment_target) AS enrolment_target,SUM(revenue_target) AS revenue_target FROM sales_targets) t;

-- 30. Daily MIS snapshot for the last reporting day (no daily payment transactions available)
SELECT @as_of_date AS report_date,l.new_leads,e.daily_enrolments,e.daily_booked_revenue,
       f.overdue_followups,p.overdue_accounts,p.overdue_amount
FROM (SELECT COUNT(*) AS new_leads FROM leads WHERE lead_date=@as_of_date) l
CROSS JOIN (SELECT COUNT(*) AS daily_enrolments,COALESCE(SUM(course_fee-discount_amount),0) AS daily_booked_revenue
            FROM enrolments WHERE enrolment_date=@as_of_date) e
CROSS JOIN (SELECT COUNT(*) AS overdue_followups FROM leads
            WHERE lead_status IN ('New','Contacted','Qualified','Negotiation') AND next_followup_date<@as_of_date) f
CROSS JOIN (SELECT COUNT(*) AS overdue_accounts,COALESCE(SUM(course_fee-discount_amount-amount_paid),0) AS overdue_amount
            FROM enrolments WHERE payment_due_date<@as_of_date AND course_fee-discount_amount-amount_paid>0) p;
