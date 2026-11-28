-- SQLBook: Code
SELECT * FROM orders_data LIMIT 100;
SELECT * FROM sellers_data;
SELECT * FROM order_reviews LIMIT 100;
SELECT * FROM order_items_data LIMIT 100;
SELECT * FROM customers_data LIMIT 100;
SELECT * FROM products_data LIMIT 100;

/*********************************************************************/
            /*Tracking Delivery performance*/


DROP TABLE IF EXISTS delivery_tracker;
CREATE TABLE delivery_tracker AS
WITH a AS (
        SELECT 
            s.seller_id,
            s.seller_city,
            s.seller_state,
            o.price,
            o.order_id,
            o.product_id
        FROM sellers_data s LEFT JOIN order_items_data o
        ON s.seller_id = o.seller_id
        WHERE num_orders > 7
    ), b AS (
        SELECT a.*,
            o.customer_id,
            o.order_status,
            order_purchase_timestamp::DATE,
            o.days_to_deliver::numeric,
            o.promised_to_deliver::numeric,
            o.delivery_status
        FROM a LEFT JOIN orders_data o ON a.order_id = o.order_id
    ), c AS (
        SELECT b.*,
            c.customer_city,
            c.customer_state
        FROM  b LEFT JOIN customers_data c ON b.customer_id = c.customer_id
    )
SELECT c.*,
    r.review_score
FROM c LEFT JOIN order_reviews r ON c.order_id = r.order_id;

SELECT * from delivery_tracker LIMIT 1000;


/*********************************************************************/
            /*Sellers Churn*/
    /* Churn Creteria: every Seller has rhithm in ordering and stopage time between orders, which we calculated to  track his churn, however, some sellers are new or ordered
    once only, so we needed to set a rule to define the churn in a way suits all sellers, so we added the 90%
/* to measure seller performance with count of orders, loyality and late orders and how all thos affects the average rate from customers reviews*/
/* data collection was stopped at the date '2018-09-03' we will use this day to investigate sellers CHURN as
    the platform-wide gap for seller is 4.47 months*/


DROP TABLE IF EXISTS sellers_tracker;
CREATE TABLE sellers_tracker AS
WITH orders_dedup AS (
    SELECT
        seller_id,
        order_id,
        MIN(order_purchase_timestamp::DATE) AS order_date,
        SUM(price)                          AS order_price,
        BOOL_OR(delivery_status = 'delay')  AS is_delayed,
        SUM(review_score)                   AS review_score
    FROM delivery_tracker
    WHERE order_status = 'delivered'
    GROUP BY seller_id, order_id
),
b AS (
    SELECT
        seller_id,
        MIN(order_date)                                AS first_order,
        MAX(order_date)                                AS last_order,
        COUNT(*)                                       AS num_orders,
        ROUND(SUM(order_price)::NUMERIC, 2)            AS total_sales,
        COUNT(*) FILTER (WHERE is_delayed)             AS delayed_orders,
        ROUND(SUM(review_score)::NUMERIC, 2)           AS SUM_rate
    FROM orders_dedup
    GROUP BY seller_id
),
d AS (
    SELECT DISTINCT seller_id, order_date
    FROM orders_dedup
),
g AS (
    SELECT
        seller_id,
        order_date,
        LAG(order_date) OVER (PARTITION BY seller_id ORDER BY order_date) AS prev_order_date
    FROM d
),
gaps AS (
    -- longest silence between two orders per seller (NULL = all orders on one day)
    SELECT
        seller_id,
        ROUND(MAX(order_date - prev_order_date) / 10.0, 2) AS max_gap_months
    FROM g
    GROUP BY seller_id
),
thr AS (
    -- global threshold: 90th percentile of the longest gap per seller
    SELECT ROUND(PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY max_gap_months)::NUMERIC, 2) AS global_gap_months
    FROM gaps
),
c AS (
    SELECT
        b.*,
        gaps.max_gap_months,
        -- GREATEST ignores NULL, so one-day sellers get the global threshold
        GREATEST(gaps.max_gap_months, thr.global_gap_months)    AS churn_threshold_months,
        ROUND(('2018-09-03'::DATE - b.last_order) / 10.0, 2)    AS months_since_lastorder,
        ROUND(b.delayed_orders * 100.0 / b.num_orders, 2)       AS delay_prcnt,
        ROUND((b.last_order - b.first_order) / 10.0, 1)         AS partner_lifetime_months,
        RANK() OVER (ORDER BY b.delayed_orders DESC)            AS rank_delay,
        RANK() OVER (ORDER BY b.num_orders DESC)                AS performance_rank,
        RANK() OVER (ORDER BY (b.last_order - b.first_order) DESC) AS loyalty_rank,
        RANK() OVER (ORDER BY b.first_order)                    AS seniority_rank
    FROM b
    LEFT JOIN gaps ON gaps.seller_id = b.seller_id
    CROSS JOIN thr
)
SELECT
    *,
    CASE WHEN months_since_lastorder > churn_threshold_months THEN 'Churned'
         ELSE 'Active'
    END AS churn_status,
    NTILE(5) OVER (ORDER BY months_since_lastorder DESC)::NUMERIC AS r_score,
    NTILE(5) OVER (ORDER BY num_orders)::NUMERIC                  AS f_score,
    NTILE(5) OVER (ORDER BY total_sales)::NUMERIC                 AS m_score,
    CASE WHEN partner_lifetime_months <= 1 THEN num_orders
         ELSE ROUND(COALESCE(num_orders / NULLIF(partner_lifetime_months, 0), 0), 2)
    END AS monthly_orders
FROM c;


SELECT* from sellers_tracker WHERE num_orders > 7;





    /* defining the options for assigning minimum number of orders*/
SELECT PERCENTILE_CONT(.9) WITHIN GROUP (ORDER BY max_gap_months) as percintile_return
FROM sellers_tracker;


SELECT PERCENTILE_CONT(.50) WITHIN GROUP (ORDER BY num_orders) as percntil50_orders
FROM sellers_tracker
WHERE churn_status = 'Active';


SELECT PERCENTILE_DISC(ARRAY[0.1, 0.25, 0.5, 0.75, 0.9, 0.95]) WITHIN GROUP (ORDER BY num_orders)
FROM sellers_tracker
WHERE churn_status = 'Active';

SELECT PERCENTILE_DISC(ARRAY[0.1, 0.25, 0.5, 0.75, 0.9, 0.95]) WITHIN GROUP (ORDER BY num_orders)
FROM sellers_tracker
WHERE churn_status = 'Churned';


/********************************************************************/


            /************** Assumption one
                                Late delivery casues sellers Churn ***********/
                /*testing the relation between late delivery and seller churn*/


SELECT 
    seller_id,
    churn_status,
    num_orders,
    delayed_orders,
    delay_prcnt,
    NTILE(4) OVER(ORDER BY num_orders ASC) as seller_group
FROM sellers_tracker
WHERE num_orders > 7
ORDER BY seller_group ASC;




        /* Hypothesis result:
            there is no evidence that the lateness in delivery having a major effect on Sellers Churn, 
                now we will test the other hypothesis about Sellers Churn*/



           /*Assumption Two
                 low rate from customer's reviews casues sellers Churn
                 testing the relation between low rate and seller churn*/

SELECT
    seller_id,
    num_orders,
    SUM_rate
FROM sellers_tracker
ORDER BY r_score ASC;


/********************************************************************/


SELECT
    d.order_id,
    d.delivery_status,
    r.review_score
FROM orders_data d
LEFT JOIN order_reviews r
    ON d.order_id = r.order_id;




                    /*Bucket 2: sellers’ performance
            Assumptions:
            3.	Some sellers making less sales without any progress.
            
            */

SELECT* from sellers_tracker WHERE num_orders > 7;



WITH a AS (
    SELECT
        seller_id,
        DATE_TRUNC('month', order_purchase_timestamp)::DATE AS order_month,
        product_id
    FROM delivery_tracker 
    WHERE order_status = 'delivered' 
), b AS (
    SELECT
        seller_id,
        MIN(order_month) OVER(PARTITION BY seller_id) AS seller_cohort,
        order_month,
        product_id
    FROM a
) 
SELECT 
    seller_cohort,
    order_month,
    COUNT(product_id) AS total_orders
FROM b 
GROUP BY seller_cohort, order_month
ORDER BY seller_cohort, order_month;


SELECT* from delivery_tracker;


DROP TABLE IF EXISTS Cohort_monthly;

CREATE TABLE Cohort_monthly as
WITH a AS (
    SELECT
        seller_id,
        DATE_TRUNC('month', order_purchase_timestamp)::DATE AS order_month,
        order_id,
        product_id,
        price
    FROM delivery_tracker 
    WHERE order_status = 'delivered'
), b AS (
    SELECT
        seller_id,
        MIN(order_month) OVER(PARTITION BY seller_id) AS cohort_month,
        order_month,
        order_id,
        product_id,
        price
    FROM a
), c as(
    SELECT 
        seller_id,
        cohort_month,
        order_month,
        COUNT(DISTINCT order_id) AS total_orders,
        sum(price) AS sales
    FROM b 
    GROUP BY seller_id, cohort_month, order_month
    ORDER BY seller_id, cohort_month, order_month
)  SELECT 
    seller_id,
    cohort_month,
    order_month,total_orders,sales
from c;



SELECT * from Cohort_monthly




DROP TABLE IF EXISTS cohort_performance;

CREATE TABLE cohort_performance AS
WITH cohort as(
SELECT 
    
    DATE_TRUNC('month', first_order)::DATE as cohort_month,
    COUNT(seller_id) as count_sellers,
    SUM(num_orders) as cohort_total_orders,
    SUM(total_sales) as cohort_total_sales,
    SUM(delayed_orders) as cohort_total_delay,
    ROUND(SUM(partner_lifetime_months),2) as cohort_SUM_lifetime,
    ROUND(MIN(months_since_lastorder),2) as cohort_recency
from sellers_tracker 
WHERE num_orders > 7 --the criteria we have set to evaluate sellers performance
AND churn_status = 'Active'
GROUP BY DATE_TRUNC('month', first_order)
ORDER BY cohort_recency DESC
), score as(
    SELECT 
    cohort_month, count_sellers, cohort_total_orders, cohort_total_sales,cohort_total_delay,cohort_SUM_lifetime, cohort_recency,
    NTILE(5) OVER(ORDER BY cohort_recency DESC) as r_score,
    NTILE(5) OVER(ORDER BY cohort_total_sales ASC) as m_score,
    NTILE(5) OVER(ORDER BY cohort_total_orders ASC) as f_score
FROM cohort
)
    SELECT 
            *,
            CONCAT( r_score,f_score, m_score) as rfm_score
    FROM score
    WHERE cohort_month < '2018-01-01' -- as data ends on august 2018 and the churn threshold is 4 months approximatly 
        ORDER BY rfm_score DESC;

select *
from cohort_performance;



    /* Growth In Sales Amount*/
with a as(
        SELECT 
            seller_id, cohort_month::DATE, order_month::DATE,sales::Numeric,
            ROW_NUMBER() OVER(PARTITION BY seller_id 
                        ORDER BY order_month ASC) as asc_sequence,
            ROW_NUMBER() OVER(PARTITION BY seller_id 
                        ORDER BY order_month DESC) as desc_sequence
        from Cohort_monthly
        WHERE cohort_month < '2018-01-01'
    ),b as(
    SELECT
        seller_id,cohort_month,
        ROUND(SUM(sales) FILTER(WHERE asc_sequence <=3),2) as a_sales,
        ROUND(SUM(sales) FILTER(WHERE desc_sequence <=3),2) as b_sales
    FROM a
    GROUP BY seller_id,cohort_month
    )
SELECT *,
    ROUND(((b_sales-a_sales)/NULLIF(a_sales,0))*100,2) as growth_rate
FROM b;



    /*Growth In Number Of Orders*/
with a as(
        SELECT 
            seller_id, cohort_month::DATE, order_month::DATE,total_orders::Numeric,
            ROW_NUMBER() OVER(PARTITION BY seller_id ORDER BY order_month ASC) as asc_sequence,
            ROW_NUMBER() OVER(PARTITION BY seller_id ORDER BY order_month DESC) as desc_sequence
        from Cohort_monthly
                WHERE cohort_month < '2018-01-01'

    ),b as(
    SELECT
        seller_id,cohort_month,
        ROUND(SUM(total_orders) FILTER(WHERE asc_sequence <=3),2) as a_orders,
        ROUND(SUM(total_orders) FILTER(WHERE desc_sequence <=3),2) as b_orders
    FROM a
    GROUP BY seller_id,cohort_month
    )
SELECT *,
    ROUND(((b_orders-a_orders)/NULLIF(a_orders,0))*100,2) as growth_rate
FROM b;





    /* Comparing Sales amount to number of orders*/

with a as(
        SELECT 
            seller_id, cohort_month::DATE, order_month::DATE,total_orders::Numeric,sales::Numeric,
            ROW_NUMBER() OVER(PARTITION BY seller_id ORDER BY order_month ASC) as asc_sequence,
            ROW_NUMBER() OVER(PARTITION BY seller_id ORDER BY order_month DESC) as desc_sequence
        from Cohort_monthly
                WHERE cohort_month < '2018-01-01'

    ),b as(
    SELECT
        seller_id,cohort_month,
        ROUND(SUM(total_orders) FILTER(WHERE asc_sequence <=3),2) as a_orders,
        ROUND(SUM(sales) FILTER(WHERE asc_sequence <=3),2) as a_sales,
        ROUND(SUM(total_orders) FILTER(WHERE desc_sequence <=3),2) as b_orders,
        ROUND(SUM(sales) FILTER(WHERE desc_sequence <=3),2) as b_sales
    FROM a
    GROUP BY seller_id,cohort_month
    )
SELECT 
        seller_id,cohort_month,a_orders,a_sales,
    ROUND(a_sales/NULLIF(a_orders,0),2) as a_order_SUM_amount,
        b_orders, b_sales,
    ROUND(b_sales/NULLIF(b_orders,0),2) as b_order_SUM_amount
FROM b;





                        /*
                        4.	Sellers are focusing on the wrong products which is not making the most profit.*/



SELECT * from cohort_performance LIMIT 100;
SELECT * from delivery_tracker LIMIT 100;


/* EVALUATING SELLERS' CHOICE REGARDING THE FOCUS AREA OF SALES AND MOST SOLD CATEGORY*/




WITH a_raw AS (
    SELECT
        d.seller_id,
        d.order_id,
        d.delivery_status,
        DATE_TRUNC('month', d.order_purchase_timestamp)::DATE AS order_month,
        d.price,
        COALESCE(c.product_category_name_english, p.product_category_name, 'unknown') AS category_name
    FROM delivery_tracker d
    LEFT JOIN products_data p ON d.product_id = p.product_id
    LEFT JOIN category_name c ON p.product_category_name = c.product_category_name
    WHERE d.order_status = 'delivered'
),
valid_sellers AS (
    -- Keep only sellers with strictly more than 7 delivered orders
    SELECT
        seller_id
    FROM a_raw
    GROUP BY seller_id
    HAVING COUNT(DISTINCT order_id) > 7
),
a AS (
    SELECT
        r.*
    FROM a_raw r
    JOIN valid_sellers vs ON r.seller_id = vs.seller_id
),
m AS (
    -- Total market sales of each category per month (filtered sellers)
    SELECT
        order_month,
        category_name,
        SUM(price) AS market_sales
    FROM a
    GROUP BY order_month, category_name
),
b AS (
    SELECT
        seller_id,
        order_month,
        ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY order_month ASC) AS asc_sequence,
        ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY order_month DESC) AS desc_sequence,
        COUNT(*) OVER (PARTITION BY seller_id) AS n_months
    FROM a
    GROUP BY seller_id, order_month
),
c AS (
    SELECT
        a.seller_id,
        a.category_name,
        SUM(a.price) FILTER (WHERE b.asc_sequence <= 3) AS a_sales,
        SUM(a.price) FILTER (WHERE b.desc_sequence <= 3) AS b_sales
    FROM a
    LEFT JOIN b ON a.seller_id = b.seller_id AND a.order_month = b.order_month
    WHERE b.n_months >= 6
    GROUP BY a.seller_id, a.category_name
),
d AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY COALESCE(a_sales, 0) DESC) AS a_rank,
        ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY COALESCE(b_sales, 0) DESC) AS b_rank
    FROM c
),
e AS (
    SELECT
        seller_id,
        MAX(category_name) FILTER (WHERE a_rank = 1) AS a_category,
        MAX(a_sales) FILTER (WHERE a_rank = 1)::numeric AS a_category_sales,
        ROUND(SUM(a_sales)::numeric, 2) AS a_total_sales,
        MAX(category_name) FILTER (WHERE b_rank = 1) AS b_category,
        MAX(b_sales) FILTER (WHERE b_rank = 1)::numeric AS b_category_sales,
        ROUND(SUM(b_sales)::numeric, 2) AS b_total_sales
    FROM d
    GROUP BY seller_id
),
mk AS (
    -- Market sales of each category during the seller's first 3 and last 3 months, and their rank
    SELECT
        seller_id,
        category_name,
        DENSE_RANK() OVER (PARTITION BY seller_id ORDER BY COALESCE(a_market_sales, 0) DESC) AS a_market_rank,
        DENSE_RANK() OVER (PARTITION BY seller_id ORDER BY COALESCE(b_market_sales, 0) DESC) AS b_market_rank
    FROM (
        SELECT
            b.seller_id,
            m.category_name,
            SUM(m.market_sales) FILTER (WHERE b.asc_sequence <= 3) AS a_market_sales,
            SUM(m.market_sales) FILTER (WHERE b.desc_sequence <= 3) AS b_market_sales
        FROM b
        JOIN m ON b.order_month = m.order_month
        WHERE b.n_months >= 6
        GROUP BY b.seller_id, m.category_name
    ) t
),
tot AS (
    -- Total Olist sales (all sellers, all categories) during the seller's first 3 and last 3 months
    SELECT
        b.seller_id,
        ROUND(SUM(m.market_sales) FILTER (WHERE b.asc_sequence <= 3)::numeric, 2) AS a_olist_sales,
        ROUND(SUM(m.market_sales) FILTER (WHERE b.desc_sequence <= 3)::numeric, 2) AS b_olist_sales
    FROM b
    JOIN m ON b.order_month = m.order_month
    WHERE b.n_months >= 6
    GROUP BY b.seller_id
),
lt AS (
    -- Number of orders and delayed orders of each seller during his first 3 and last 3 months
    SELECT
        b.seller_id,
        COUNT(DISTINCT a.order_id) FILTER (WHERE b.asc_sequence <= 3) AS a_orders,
        COUNT(DISTINCT a.order_id) FILTER (
            WHERE b.asc_sequence <= 3 AND LOWER(TRIM(a.delivery_status)) = 'delay'
        ) AS a_late_orders,
        COUNT(DISTINCT a.order_id) FILTER (WHERE b.desc_sequence <= 3) AS b_orders,
        COUNT(DISTINCT a.order_id) FILTER (
            WHERE b.desc_sequence <= 3 AND LOWER(TRIM(a.delivery_status)) = 'delay'
        ) AS b_late_orders
    FROM a
    JOIN b ON a.seller_id = b.seller_id AND a.order_month = b.order_month
    WHERE b.n_months >= 6
    GROUP BY b.seller_id
),
f AS (
    SELECT
        e.*,
        mk1.a_market_rank,
        mk2.b_market_rank,
        tot.a_olist_sales,
        tot.b_olist_sales,
        ROUND(lt.a_late_orders::numeric / NULLIF(lt.a_orders, 0) * 100, 1) AS a_late_rate,
        ROUND(lt.b_late_orders::numeric / NULLIF(lt.b_orders, 0) * 100, 1) AS b_late_rate
    FROM e
    LEFT JOIN mk mk1 ON e.seller_id = mk1.seller_id AND e.a_category = mk1.category_name
    LEFT JOIN mk mk2 ON e.seller_id = mk2.seller_id AND e.b_category = mk2.category_name
    LEFT JOIN tot ON e.seller_id = tot.seller_id
    LEFT JOIN lt ON e.seller_id = lt.seller_id
),
ended AS (
    SELECT
        seller_id,
        a_category,
        a_total_sales,
        ROUND((a_category_sales / a_total_sales) * 100) AS a_category_share,
        a_market_rank,
        a_olist_sales,
        a_late_rate,
        b_category,
        b_total_sales,
        ROUND((b_category_sales / b_total_sales) * 100) AS b_category_share,
        b_market_rank,
        b_olist_sales,
        b_late_rate,
        CASE
            WHEN a_category = b_category THEN 'SAME'
            ELSE 'CHANGED'
        END AS category_change_status,
        CASE
            WHEN b_total_sales > a_total_sales THEN 'SALES INCREASED'
            WHEN a_total_sales > b_total_sales THEN 'SALES DROPPED'
            ELSE 'NO CHANGE'
        END AS sales_status,
        CASE
            WHEN a_market_rank > b_market_rank THEN 'RIGHT CATEGORY'
            WHEN a_market_rank < b_market_rank THEN 'WRONG CATEGORY'
            ELSE 'NO DIFFERENCE'
        END AS market_choice_status,
        CASE
            WHEN a_olist_sales > b_olist_sales THEN 'OLIST DROPPED'
            WHEN a_olist_sales < b_olist_sales THEN 'OLIST GROWED'
            ELSE 'OLIST STABLE'
        END AS olist_status
    FROM f
)
SELECT
    seller_id,
    sales_status,
    olist_status,
    category_change_status,
    market_choice_status,
    CASE 
        WHEN b_late_rate > a_late_rate THEN  'STARTED DELAY'
        WHEN a_late_rate > b_late_rate THEN  'STARTED COMMIT'
        ELSE  'NO CHANGE'
    END delivery_performance
FROM ended
ORDER BY sales_status;


/*************************************************************
**************************************************************
**************************************************************/





WITH a_raw AS (
    SELECT
        d.seller_id,
        d.order_id,
        d.delivery_status,
        DATE_TRUNC('month', d.order_purchase_timestamp)::DATE AS order_month,
        d.price,
        COALESCE(c.product_category_name_english, p.product_category_name, 'unknown') AS category_name
    FROM delivery_tracker d
    LEFT JOIN products_data p ON d.product_id = p.product_id
    LEFT JOIN category_name c ON p.product_category_name = c.product_category_name
    WHERE d.order_status = 'delivered'
),
valid_sellers AS (
    -- Keep only sellers with strictly more than 7 delivered orders
    SELECT
        seller_id
    FROM a_raw
    GROUP BY seller_id
    HAVING COUNT(DISTINCT order_id) > 7
),
a AS (
    SELECT
        r.*
    FROM a_raw r
    JOIN valid_sellers vs ON r.seller_id = vs.seller_id
),
m AS (
    -- Total market sales of each category per month (filtered sellers)
    SELECT
        order_month,
        category_name,
        SUM(price) AS market_sales
    FROM a
    GROUP BY order_month, category_name
),
b AS (
    SELECT
        seller_id,
        order_month,
        ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY order_month ASC) AS asc_sequence,
        ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY order_month DESC) AS desc_sequence,
        COUNT(*) OVER (PARTITION BY seller_id) AS n_months
    FROM a
    GROUP BY seller_id, order_month
),
c AS (
    SELECT
        a.seller_id,
        a.category_name,
        SUM(a.price) FILTER (WHERE b.asc_sequence <= 3) AS a_sales,
        SUM(a.price) FILTER (WHERE b.desc_sequence <= 3) AS b_sales
    FROM a
    LEFT JOIN b ON a.seller_id = b.seller_id AND a.order_month = b.order_month
    WHERE b.n_months >= 6
    GROUP BY a.seller_id, a.category_name
),
d AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY COALESCE(a_sales, 0) DESC) AS a_rank,
        ROW_NUMBER() OVER (PARTITION BY seller_id ORDER BY COALESCE(b_sales, 0) DESC) AS b_rank
    FROM c
),
e AS (
    SELECT
        seller_id,
        MAX(category_name) FILTER (WHERE a_rank = 1) AS a_category,
        MAX(a_sales) FILTER (WHERE a_rank = 1)::numeric AS a_category_sales,
        ROUND(SUM(a_sales)::numeric, 2) AS a_total_sales,
        MAX(category_name) FILTER (WHERE b_rank = 1) AS b_category,
        MAX(b_sales) FILTER (WHERE b_rank = 1)::numeric AS b_category_sales,
        ROUND(SUM(b_sales)::numeric, 2) AS b_total_sales
    FROM d
    GROUP BY seller_id
),
mk AS (
    -- Market sales of each category during the seller's first 3 and last 3 months, and their rank
    SELECT
        seller_id,
        category_name,
        DENSE_RANK() OVER (PARTITION BY seller_id ORDER BY COALESCE(a_market_sales, 0) DESC) AS a_market_rank,
        DENSE_RANK() OVER (PARTITION BY seller_id ORDER BY COALESCE(b_market_sales, 0) DESC) AS b_market_rank
    FROM (
        SELECT
            b.seller_id,
            m.category_name,
            SUM(m.market_sales) FILTER (WHERE b.asc_sequence <= 3) AS a_market_sales,
            SUM(m.market_sales) FILTER (WHERE b.desc_sequence <= 3) AS b_market_sales
        FROM b
        JOIN m ON b.order_month = m.order_month
        WHERE b.n_months >= 6
        GROUP BY b.seller_id, m.category_name
    ) t
),
tot AS (
    -- Total Olist sales (all sellers, all categories) during the seller's first 3 and last 3 months
    SELECT
        b.seller_id,
        ROUND(SUM(m.market_sales) FILTER (WHERE b.asc_sequence <= 3)::numeric, 2) AS a_olist_sales,
        ROUND(SUM(m.market_sales) FILTER (WHERE b.desc_sequence <= 3)::numeric, 2) AS b_olist_sales
    FROM b
    JOIN m ON b.order_month = m.order_month
    WHERE b.n_months >= 6
    GROUP BY b.seller_id
),
lt AS (
    -- Number of orders and delayed orders of each seller during his first 3 and last 3 months
    SELECT
        b.seller_id,
        COUNT(DISTINCT a.order_id) FILTER (WHERE b.asc_sequence <= 3) AS a_orders,
        COUNT(DISTINCT a.order_id) FILTER (
            WHERE b.asc_sequence <= 3 AND LOWER(TRIM(a.delivery_status)) = 'delay'
        ) AS a_late_orders,
        COUNT(DISTINCT a.order_id) FILTER (WHERE b.desc_sequence <= 3) AS b_orders,
        COUNT(DISTINCT a.order_id) FILTER (
            WHERE b.desc_sequence <= 3 AND LOWER(TRIM(a.delivery_status)) = 'delay'
        ) AS b_late_orders
    FROM a
    JOIN b ON a.seller_id = b.seller_id AND a.order_month = b.order_month
    WHERE b.n_months >= 6
    GROUP BY b.seller_id
),
oi AS (
    -- One row per (order, seller): number of products (rows) and items sales
    SELECT
        order_id,
        seller_id,
        COUNT(*) AS n_products,
        SUM(price) AS items_sales
    FROM order_items_data
    GROUP BY order_id, seller_id
),
ord AS (
    -- One row per (seller, order) with its month, using the same filtered/delivered orders
    SELECT DISTINCT
        seller_id,
        order_id,
        order_month
    FROM a
),
av AS (
    -- Average product price and average order price in first 3 and last 3 months
    SELECT
        b.seller_id,
        SUM(oi.items_sales) FILTER (WHERE b.asc_sequence <= 3)
            / NULLIF(SUM(oi.n_products) FILTER (WHERE b.asc_sequence <= 3), 0) AS a_avg_product_price,
        SUM(oi.items_sales) FILTER (WHERE b.desc_sequence <= 3)
            / NULLIF(SUM(oi.n_products) FILTER (WHERE b.desc_sequence <= 3), 0) AS b_avg_product_price,
        SUM(oi.items_sales) FILTER (WHERE b.asc_sequence <= 3)
            / NULLIF(COUNT(DISTINCT ord.order_id) FILTER (WHERE b.asc_sequence <= 3), 0) AS a_avg_order_price,
        SUM(oi.items_sales) FILTER (WHERE b.desc_sequence <= 3)
            / NULLIF(COUNT(DISTINCT ord.order_id) FILTER (WHERE b.desc_sequence <= 3), 0) AS b_avg_order_price
    FROM ord
    JOIN b  ON ord.seller_id = b.seller_id AND ord.order_month = b.order_month
    JOIN oi ON ord.order_id = oi.order_id AND ord.seller_id = oi.seller_id
    WHERE b.n_months >= 6
    GROUP BY b.seller_id
),
f AS (
    SELECT
        e.*,
        mk1.a_market_rank,
        mk2.b_market_rank,
        tot.a_olist_sales,
        tot.b_olist_sales,
        ROUND(lt.a_late_orders::numeric / NULLIF(lt.a_orders, 0) * 100, 1) AS a_late_rate,
        ROUND(lt.b_late_orders::numeric / NULLIF(lt.b_orders, 0) * 100, 1) AS b_late_rate
    FROM e
    LEFT JOIN mk mk1 ON e.seller_id = mk1.seller_id AND e.a_category = mk1.category_name
    LEFT JOIN mk mk2 ON e.seller_id = mk2.seller_id AND e.b_category = mk2.category_name
    LEFT JOIN tot ON e.seller_id = tot.seller_id
    LEFT JOIN lt ON e.seller_id = lt.seller_id
),
ended AS (
    SELECT
        seller_id,
        a_category,
        a_total_sales,
        ROUND((a_category_sales / a_total_sales) * 100) AS a_category_share,
        a_market_rank,
        a_olist_sales,
        a_late_rate,
        b_category,
        b_total_sales,
        ROUND((b_category_sales / b_total_sales) * 100) AS b_category_share,
        b_market_rank,
        b_olist_sales,
        b_late_rate,
        CASE
            WHEN a_category = b_category THEN 'SAME'
            ELSE 'CHANGED'
        END AS category_change_status,
        CASE
            WHEN b_total_sales > a_total_sales THEN 'SALES INCREASED'
            WHEN a_total_sales > b_total_sales THEN 'SALES DROPPED'
            ELSE 'NO CHANGE'
        END AS sales_status,
        CASE
            WHEN a_market_rank > b_market_rank THEN 'RIGHT CATEGORY'
            WHEN a_market_rank < b_market_rank THEN 'WRONG CATEGORY'
            ELSE 'NO DIFFERENCE'
        END AS market_choice_status,
        CASE
            WHEN a_olist_sales > b_olist_sales THEN 'OLIST DROPPED'
            WHEN a_olist_sales < b_olist_sales THEN 'OLIST GROWED'
            ELSE 'OLIST STABLE'
        END AS olist_status
    FROM f
)
SELECT
    ended.seller_id,
    ended.sales_status,
    ended.olist_status,
    ended.category_change_status,
    ended.market_choice_status,
    CASE
        WHEN ended.b_late_rate > ended.a_late_rate THEN 'STARTED DELAY'
        WHEN ended.a_late_rate > ended.b_late_rate THEN 'STARTED COMMIT'
        ELSE 'NO CHANGE'
    END AS delivery_performance,
    CASE
        WHEN av.b_avg_product_price < av.a_avg_product_price THEN 'DROPPED'
        ELSE 'NOT DROPPED'
    END AS average_product_status,
    CASE
        WHEN av.b_avg_order_price < av.a_avg_order_price THEN 'DROPPED'
        ELSE 'NOT DROPPED'
    END AS average_order_status
FROM ended
LEFT JOIN av ON ended.seller_id = av.seller_id
ORDER BY ended.sales_status;






