# Olist Sellers Performance

A data analysis of **seller churn** and **seller sales performance** on the Olist Brazilian e-commerce marketplace, built with PostgreSQL and Python.

**Full write-up with charts:** [Olist Sellers Performance: Why Sellers Churn and Why Their Sales Don’t Grow](https://theanalyticsolution.wixsite.com/analytic-solution/post/olist-sellers-performance-why-sellers-churn-and-why-their-sales-don-t-grow)

---

## Business Problem

Olist's revenue is stable, but the platform is facing rising seller churn and more customer complaints. This project asks two questions:

1. **Why do sellers churn?**
2. **Why do some sellers' sales not grow over time?**

Eight hypotheses were turned into testable statements, each investigated with SQL, exploratory charts, and statistical tests.

## Key Findings

- **Order volume is the strongest observable churn driver.** Sellers with fewer orders are significantly more likely to churn.
- **Late delivery has no statistically significant direct effect on churn**, but late orders are far more likely to receive a low rating (about 55% vs. 11% for on-time orders). Customer ratings are only a weak churn signal.
- **Sellers are not less active, but their sales do not grow.** Comparing each seller's first three months with the last three, the number of orders increased significantly (average 3.22 vs. 3.64, p = 0.007), while sales did not (average 535 vs. 545, p = 0.73) and average order value did not change significantly.
- **Product-related variables matter more than operational ones.** Falling average item value, moving to a lower-ranked category, and Olist-wide sales drops were each associated with a higher chance of a seller's sales dropping.
- **Every model explains less than 2% of the variation**, so the results narrow down possible causes rather than prove one.

| Driver of seller sales drop | Evidence strength (relative to the other drivers tested) |
|---|---|
| Average item value | High |
| Category ranking | Medium |
| Platform (Olist) performance | Medium |
| Category change alone | Weak |
| Delivery performance | Weak / unexpected |

## Hypotheses Tested

### Bucket 1: Seller churn

| # | Hypothesis | Method | Result |
|---|---|---|---|
| 1 | Late delivery causes seller churn | Logistic regression (delay %, logged order count) | Not supported. Order volume is significant |
| 2 | Customer ratings lead to seller churn | Logistic regression (average rating, logged order count) | Weak signal only |

### Bucket 2: Seller performance

| # | Hypothesis | Method | Result |
|---|---|---|---|
| 3 | Some sellers make less sales without any progress | Paired t-tests, first 3 vs. last 3 months | Orders grew, sales and average order value did not |
| 4 | Product category selection is associated with lower sales growth | Category change status (changed vs. stayed) | Category change alone is not a clear driver |
| 5 | Category ranking change is associated with sales performance | Logistic regression | Lower-ranked category linked to more sales drops |
| 6 | Changes in delivery performance are associated with sales decline | Logistic regression | Weak and unexpected |
| 7 | Olist overall sales are associated with seller sales | Logistic regression | Real but small effect |
| 8 | Changes in average item value are associated with seller sales | Logistic regression | Strongest of the drivers tested |

## Methodology Highlights

- **Churn definition.** The dataset does not record when a seller leaves, so churn is defined by inactivity. A seller is *churned* if the time since their last order (up to 3 September 2018) exceeds both their own longest gap between orders and a platform-wide threshold of 4.47 months (the 90th percentile of the longest gap per seller). Only delivered orders are used.
- **Minimum activity filter.** Delivery metrics use sellers with more than 7 orders, so one late order does not distort a seller's delay rate.
- **Seller-level comparison.** Cohort-level monthly growth rates produced mostly zeros because sellers have few orders per month. Instead, each seller's average of the first three months is compared with the average of the last three months.
- **Sample for the performance analysis.** Active (non-churned) sellers with at least 6 months of activity who joined before 2018, so the two periods do not overlap and the incomplete late-2018 data is excluded.
- **Category ranking.** For each period, every category is ranked by total Olist market sales over the seller's own first or last three months. This separates a seller's choice from general market conditions.
- **Statistical tests.** Paired t-tests for before/after comparisons and logistic regression (`statsmodels`) for drivers of churn and sales drops.

## Limitations

- Churn is a behavioral proxy: an inactive seller may not have actually left, and recent churn is likely understated.
- Pricing strategy, promotions, competition, inventory, and acquisition channels are not in the dataset, so they could not be evaluated.
- Results show association, not causation.
- The original profitability hypothesis (increase sales 15% in high-margin products) could not be tested because the data contains no cost or margin information.

## Recommendations

- Monitor sellers with low order volume and set up early-warning retention programs (sellers who churn had a median of about 2.7 orders per month).
- Track seller rating trends and investigate sudden declines.
- Monitor sellers whose average item value drops significantly.
- Report on category migration and category ranking changes to spot sellers moving toward weaker categories.
- Collect pricing, promotion, inventory, and customer acquisition data for the next phase of analysis.

## Repository Contents

| File | Description |
|---|---|
| `postgres.session.sql` | SQL: delivery tracking table, churn definition, seller and cohort tables |
| `python code.ipynb` | Python notebook: statistical tests, regressions, and charts |
| `Project.docx` | Full project report |
| `About The Tables.docx` | Description of the tables used |

## Tools

PostgreSQL, Python (pandas, statsmodels, SciPy), VS Code

## Data

The analysis uses the public [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce). The data files are not included in this repository.

## How to Reproduce

1. Download the Olist dataset and load the tables into a PostgreSQL database (see `About The Tables.docx` for the tables and columns used).
2. Run `postgres.session.sql` to build the analysis tables.
3. Open `python code.ipynb`, set your database connection, and run the cells in order.

## Author

**Moustafa Elboghdady**
[GitHub](https://github.com/MoustafaElboghdady)
