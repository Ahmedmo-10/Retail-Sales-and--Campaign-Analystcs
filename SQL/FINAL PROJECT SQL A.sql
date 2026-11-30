-- 1) row count of the 8 original tables
SELECT 'transaction_data' AS table_name, COUNT(*) AS row_count FROM transaction_data
UNION ALL SELECT 'causal_data', COUNT(*) FROM causal_data
UNION ALL SELECT 'product', COUNT(*) FROM product
UNION ALL SELECT 'hh_demographic', COUNT(*) FROM hh_demographic
UNION ALL SELECT 'campaign_desc', COUNT(*) FROM campaign_desc
UNION ALL SELECT 'campaign_table', COUNT(*) FROM campaign_table
UNION ALL SELECT 'coupon', COUNT(*) FROM coupon
UNION ALL SELECT 'coupon_redempt', COUNT(*) FROM coupon_redempt;

-- 2) create the 5 dimension tables

-- dim_date
CREATE TABLE dim_date (
    date_key INT,
    week_no INT,
    week_start_date_key INT,
    day_of_week_no INT,
    year_no INT,
    quarter_no INT,
    period_no INT
);

-- dim_store
CREATE TABLE dim_store (
    store_id BIGINT
);

-- dim_product
CREATE TABLE dim_product (
    product_id BIGINT,
    department TEXT,
    commodity_desc TEXT,
    sub_commodity_desc TEXT,
    brand_type TEXT,
    manufacturer_id BIGINT,
    package_size TEXT
);

-- dim_household
CREATE TABLE dim_household (
    household_id BIGINT,
    has_demographics BOOLEAN,
    age_group TEXT,
    income_group TEXT,
    marital_status TEXT,
    homeowner_status TEXT,
    household_composition TEXT,
    household_size TEXT,
    household_size_num NUMERIC,
    kids_category TEXT
);

-- dim_campaign
CREATE TABLE dim_campaign (
    campaign_id BIGINT,
    campaign_type TEXT,
    start_day INT,
    end_day INT,
    campaign_length_days INT
);

-- 3) fill the dimensions

-- dim_date: one row per day from the first day to the last day in the data
INSERT INTO dim_date
SELECT
    day,
    ((day + 1) / 7) + 1,
    GREATEST((((day + 1) / 7) * 7) - 1, 1),
    ((day + 1) % 7) + 1,
    ((day - 1) / 364) + 1,
    (((day - 1) % 364) / 91) + 1,
    (((day - 1) % 364) / 28) + 1
FROM (
    SELECT generate_series(MIN(d), MAX(d)) AS day
    FROM (
        SELECT day AS d FROM transaction_data
        UNION ALL SELECT day FROM coupon_redempt
        UNION ALL SELECT "START_DAY" FROM campaign_desc
        UNION ALL SELECT "END_DAY" FROM campaign_desc
        UNION ALL SELECT week_no * 7 FROM causal_data
    ) x
) g;

-- dim_store: every store id in the data
INSERT INTO dim_store
SELECT store_id FROM transaction_data
UNION
SELECT store_id FROM causal_data;

-- dim_product: every product id with its details (missing details = 'Unknown')
INSERT INTO dim_product
SELECT
    a.product_id,
    COALESCE(p.department, 'Unknown'),
    COALESCE(p.commodity_desc, 'Unknown'),
    COALESCE(p.sub_commodity_desc, 'Unknown'),
    COALESCE(p.brand, 'Unknown'),
    p.manufacturer_id,
    COALESCE(p.package_size, 'Unknown')
FROM (
    SELECT product_id FROM product
    UNION SELECT product_id FROM transaction_data
    UNION SELECT product_id FROM causal_data
    UNION SELECT product_id FROM coupon
) a
LEFT JOIN product p ON p.product_id = a.product_id;

-- dim_household: every household id with its demographics (missing demographics = 'Unknown')
INSERT INTO dim_household
SELECT
    a.household_id,
    (h.household_id IS NOT NULL),
    COALESCE(h.age_group, 'Unknown'),
    COALESCE(h.income_group, 'Unknown'),
    COALESCE(h.marital_status, 'Unknown'),
    COALESCE(h.homeowner_status, 'Unknown'),
    COALESCE(h.household_composition, 'Unknown'),
    COALESCE(h.household_size, 'Unknown'),
    h.household_size_num,
    COALESCE(h.kids_category, 'Unknown')
FROM (
    SELECT household_id FROM transaction_data
    UNION SELECT household_id FROM campaign_table
    UNION SELECT household_id FROM coupon_redempt
    UNION SELECT household_id FROM hh_demographic
) a
LEFT JOIN hh_demographic h ON h.household_id = a.household_id;

-- dim_campaign: every campaign id with its description (missing details = 'Unknown' or NULL)
INSERT INTO dim_campaign
SELECT
    a.campaign_id,
    COALESCE(c.campaign_type::text, 'Unknown'),
    c."START_DAY",
    c."END_DAY",
    c.campaign_length_days
FROM (
    SELECT campaign_id FROM campaign_desc
    UNION SELECT campaign_id FROM campaign_table
    UNION SELECT campaign_id FROM coupon
    UNION SELECT campaign_id FROM coupon_redempt
) a
LEFT JOIN campaign_desc c ON c.campaign_id = a.campaign_id;

-- 4) primary keys 
DELETE FROM dim_store WHERE store_id IS NULL;
DELETE FROM dim_product WHERE product_id IS NULL;
DELETE FROM dim_household WHERE household_id IS NULL;
DELETE FROM dim_campaign WHERE campaign_id IS NULL;

ALTER TABLE dim_date ADD PRIMARY KEY (date_key);
ALTER TABLE dim_store ADD PRIMARY KEY (store_id);
ALTER TABLE dim_product ADD PRIMARY KEY (product_id);
ALTER TABLE dim_household ADD PRIMARY KEY (household_id);
ALTER TABLE dim_campaign ADD PRIMARY KEY (campaign_id);

ALTER TABLE product ADD CONSTRAINT pk_product PRIMARY KEY (product_id);
ALTER TABLE campaign_desc ADD CONSTRAINT pk_campaign_desc PRIMARY KEY (campaign_id);
ALTER TABLE hh_demographic ADD CONSTRAINT pk_hh_demographic PRIMARY KEY (household_id);

-- 5) foreign keys
ALTER TABLE product ADD CONSTRAINT fk_product_dim FOREIGN KEY (product_id) REFERENCES dim_product (product_id);
ALTER TABLE hh_demographic ADD CONSTRAINT fk_hhdemo_dim FOREIGN KEY (household_id) REFERENCES dim_household (household_id);
ALTER TABLE campaign_desc ADD CONSTRAINT fk_campdesc_dim FOREIGN KEY (campaign_id) REFERENCES dim_campaign (campaign_id);

ALTER TABLE transaction_data ADD CONSTRAINT fk_trans_product FOREIGN KEY (product_id) REFERENCES dim_product (product_id);
ALTER TABLE transaction_data ADD CONSTRAINT fk_trans_household FOREIGN KEY (household_id) REFERENCES dim_household (household_id);
ALTER TABLE transaction_data ADD CONSTRAINT fk_trans_store FOREIGN KEY (store_id) REFERENCES dim_store (store_id);
ALTER TABLE transaction_data ADD CONSTRAINT fk_trans_day FOREIGN KEY (day) REFERENCES dim_date (date_key);

ALTER TABLE causal_data ADD CONSTRAINT fk_causal_product FOREIGN KEY (product_id) REFERENCES dim_product (product_id);
ALTER TABLE causal_data ADD CONSTRAINT fk_causal_store FOREIGN KEY (store_id) REFERENCES dim_store (store_id);

ALTER TABLE campaign_table ADD CONSTRAINT fk_camptab_household FOREIGN KEY (household_id) REFERENCES dim_household (household_id);
ALTER TABLE campaign_table ADD CONSTRAINT fk_camptab_campaign FOREIGN KEY (campaign_id) REFERENCES dim_campaign (campaign_id);

ALTER TABLE coupon ADD CONSTRAINT fk_coupon_campaign FOREIGN KEY (campaign_id) REFERENCES dim_campaign (campaign_id);
ALTER TABLE coupon ADD CONSTRAINT fk_coupon_product FOREIGN KEY (product_id) REFERENCES dim_product (product_id);

ALTER TABLE coupon_redempt ADD CONSTRAINT fk_redempt_household FOREIGN KEY (household_id) REFERENCES dim_household (household_id);
ALTER TABLE coupon_redempt ADD CONSTRAINT fk_redempt_campaign FOREIGN KEY (campaign_id) REFERENCES dim_campaign (campaign_id);
ALTER TABLE coupon_redempt ADD CONSTRAINT fk_redempt_day FOREIGN KEY (day) REFERENCES dim_date (date_key);

-- 6) checks
SELECT 'products' AS check_name,
       COUNT(DISTINCT t.product_id) AS ids_in_data,
       COUNT(DISTINCT d.product_id) AS ids_in_dim,
       CASE WHEN COUNT(DISTINCT t.product_id) = COUNT(DISTINCT d.product_id) THEN 'OK' ELSE 'CHECK' END AS status
FROM transaction_data t
LEFT JOIN dim_product d ON d.product_id = t.product_id
UNION ALL
SELECT 'households',
       COUNT(DISTINCT t.household_id),
       COUNT(DISTINCT d.household_id),
       CASE WHEN COUNT(DISTINCT t.household_id) = COUNT(DISTINCT d.household_id) THEN 'OK' ELSE 'CHECK' END
FROM transaction_data t
LEFT JOIN dim_household d ON d.household_id = t.household_id
UNION ALL
SELECT 'stores',
       COUNT(DISTINCT t.store_id),
       COUNT(DISTINCT d.store_id),
       CASE WHEN COUNT(DISTINCT t.store_id) = COUNT(DISTINCT d.store_id) THEN 'OK' ELSE 'CHECK' END
FROM transaction_data t
LEFT JOIN dim_store d ON d.store_id = t.store_id;


SELECT
    COUNT(*) AS mismatched_days,
    CASE WHEN COUNT(*) = 0 THEN 'OK' ELSE 'CHECK' END AS status
FROM (SELECT DISTINCT day, week_no FROM transaction_data) t
JOIN dim_date d ON d.date_key = t.day
WHERE d.week_no <> t.week_no;

-- row count of each dimension
SELECT 'dim_date' AS dim, COUNT(*) FROM dim_date
UNION ALL SELECT 'dim_store', COUNT(*) FROM dim_store
UNION ALL SELECT 'dim_product', COUNT(*) FROM dim_product
UNION ALL SELECT 'dim_household', COUNT(*) FROM dim_household
UNION ALL SELECT 'dim_campaign', COUNT(*) FROM dim_campaign;



-- vw_sales_by_week: sales, units and baskets per week (the sales trend over time)
CREATE OR REPLACE VIEW vw_sales_by_week AS
SELECT
    d.week_no,
    COUNT(DISTINCT t.basket_id) AS total_baskets,
    SUM(t.quantity) AS total_units,
    ROUND(SUM(t.sales_value)::numeric, 2) AS total_sales
FROM transaction_data t
JOIN dim_date d ON d.date_key = t.day
GROUP BY d.week_no
ORDER BY d.week_no;

-- vw_department_performance: sales of each department and its share of the total sales
CREATE OR REPLACE VIEW vw_department_performance AS
SELECT
    p.department,
    COUNT(DISTINCT p.product_id) AS total_products,
    COUNT(DISTINCT t.basket_id) AS total_baskets,
    SUM(t.quantity) AS total_units,
    ROUND(SUM(t.sales_value)::numeric, 2) AS total_sales,
    ROUND((SUM(t.sales_value) / (SELECT SUM(sales_value) FROM transaction_data) * 100)::numeric, 2) AS sales_pct
FROM transaction_data t
JOIN dim_product p ON p.product_id = t.product_id
GROUP BY p.department
ORDER BY total_sales DESC;

-- vw_campaign_performance: for each campaign, how many households were targeted, how many coupons were issued and how many were redeemed
CREATE OR REPLACE VIEW vw_campaign_performance AS
SELECT
    c.campaign_id,
    c.campaign_type,
    c.campaign_length_days,
    COALESCE(ct.targeted_households, 0) AS targeted_households,
    COALESCE(cp.coupons_issued, 0) AS coupons_issued,
    COALESCE(r.coupons_redeemed, 0) AS coupons_redeemed,
    ROUND(COALESCE(r.coupons_redeemed, 0)::numeric / NULLIF(cp.coupons_issued, 0) * 100, 2) AS redemption_pct
FROM dim_campaign c
LEFT JOIN (
    SELECT campaign_id, COUNT(DISTINCT household_id) AS targeted_households
    FROM campaign_table
    GROUP BY campaign_id
) ct ON ct.campaign_id = c.campaign_id
LEFT JOIN (
    SELECT campaign_id, COUNT(*) AS coupons_issued
    FROM coupon
    GROUP BY campaign_id
) cp ON cp.campaign_id = c.campaign_id
LEFT JOIN (
    SELECT campaign_id, COUNT(*) AS coupons_redeemed
    FROM coupon_redempt
    GROUP BY campaign_id
) r ON r.campaign_id = c.campaign_id
ORDER BY c.campaign_id;

-- test the views
SELECT 'vw_sales_by_week' AS view_name, COUNT(*) AS rows FROM vw_sales_by_week
UNION ALL SELECT 'vw_department_performance', COUNT(*) FROM vw_department_performance
UNION ALL SELECT 'vw_campaign_performance', COUNT(*) FROM vw_campaign_performance;

-- 8) analysis queries (each one answers a different question)

-- analysis 1: the top 10 products by total sales
SELECT
    p.product_id,
    p.department,
    p.commodity_desc,
    p.brand_type,
    SUM(t.quantity) AS units_sold,
    COUNT(DISTINCT t.basket_id) AS total_baskets,
    ROUND(SUM(t.sales_value)::numeric, 2) AS total_sales
FROM transaction_data t
JOIN dim_product p ON p.product_id = t.product_id
GROUP BY p.product_id, p.department, p.commodity_desc, p.brand_type
ORDER BY total_sales DESC
LIMIT 10;

-- analysis 2: sales share of the national brand against the private brand
SELECT
    p.brand_type,
    COUNT(DISTINCT p.product_id) AS total_products,
    COUNT(DISTINCT t.basket_id) AS total_baskets,
    SUM(t.quantity) AS units_sold,
    ROUND(SUM(t.sales_value)::numeric, 2) AS total_sales,
    ROUND((SUM(t.sales_value) / (SELECT SUM(sales_value) FROM transaction_data) * 100)::numeric, 2) AS sales_pct
FROM transaction_data t
JOIN dim_product p ON p.product_id = t.product_id
GROUP BY p.brand_type
ORDER BY total_sales DESC;

-- analysis 3: how much each income group spends, and the average spend per household in it
SELECT
    h.income_group,
    COUNT(DISTINCT t.household_id) AS total_households,
    COUNT(DISTINCT t.basket_id) AS total_baskets,
    ROUND(SUM(t.sales_value)::numeric, 2) AS total_sales,
    ROUND((SUM(t.sales_value)::numeric / COUNT(DISTINCT t.household_id)), 2) AS avg_sales_per_household
FROM transaction_data t
JOIN dim_household h ON h.household_id = t.household_id
WHERE h.income_group <> 'Unknown'
GROUP BY h.income_group
ORDER BY total_sales DESC;

-- analysis 4: the stores that sell more than the average store
SELECT
    t.store_id,
    COUNT(DISTINCT t.household_id) AS total_households,
    COUNT(DISTINCT t.basket_id) AS total_baskets,
    ROUND(SUM(t.sales_value)::numeric, 2) AS total_sales
FROM transaction_data t
WHERE t.store_id IS NOT NULL
GROUP BY t.store_id
HAVING SUM(t.sales_value) > (
    SELECT AVG(store_sales)
    FROM (
        SELECT SUM(sales_value) AS store_sales
        FROM transaction_data
        WHERE store_id IS NOT NULL
        GROUP BY store_id
    ) s
)
ORDER BY total_sales DESC;

-- analysis 5: sales of the products when they are on display or in the mailer and when they are not
SELECT
    c.display,
    c.mailer,
    COUNT(DISTINCT t.basket_id) AS total_baskets,
    SUM(t.quantity) AS units_sold,
    ROUND(SUM(t.sales_value)::numeric, 2) AS total_sales
FROM transaction_data t
JOIN causal_data c ON c.product_id = t.product_id
    AND c.store_id = t.store_id
    AND c.week_no = t.week_no
GROUP BY c.display, c.mailer
ORDER BY total_sales DESC;