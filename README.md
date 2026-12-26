# Zippto Night Owl: Night Delivery Analysis

## About
Zippto launched night delivery (00:00 to 04:00 IST) on 28 September 2026. This project analyses how it performed, using SQL and Power BI, and answers 12 business questions.

## Dashboard
[View the Power BI dashboard](https://app.powerbi.com/groups/me/reports/9829a402-840a-4198-93ca-6e295fad9f41?ctid=56c1d497-700b-49cf-8f8d-3dd6b20d522f&pbi_source=linkShare) (sign-in and access permission required)

## Dataset
About 340,000 raw order rows over 16 weeks (from 3 August 2026), with customers, stores, riders, rider cost by hour, experiment groups and a cost sheet. The data files are not included in this repository.

## Tools
MySQL 8 (Workbench) and Power BI.

## Data cleaning
1. Converted UTC timestamps to IST
2. Standardised the city names to Bengaluru, Mumbai, Gurugram and Hyderabad
3. Removed duplicate rows and test orders
4. Linked refund rows to their original orders
5. Kept delivered orders only

## Definitions
- **Night:** orders placed from 00:00 up to 04:00 IST. All other orders are day.
- **Since launch:** on or after 28 September 2026, 00:00 IST.
- **Contribution margin:** 22% of (GMV − discount) + delivery fee − rider cost − ₹7 packaging − night store cost (₹2,300 per night-enabled store per night).

## Results
| # | Question | Answer |
|---|---|---|
| 1 | Delivered orders (16 weeks) | 316,981 |
| 2 | Net GMV by city since launch | Bengaluru ₹32,123,771.74, Mumbai ₹29,164,027.49, Gurugram ₹17,017,372.66, Hyderabad ₹16,815,852.52 |
| 3 | Night share of orders | 16.89% |
| 4 | Average order value, night / day | ₹475.08 / ₹575.30 |
| 5 | On-time %, night / day | 80.31% / 66.58% |
| 6 | Contribution margin per order, night / day | −₹21.52 / ₹97.17 |
| 7 | City with the most negative night margin | Hyderabad, −₹52.14 |
| 8 | Night repeat rate | 85.72% |
| 9 | Refund rate, night / day | 2.72% / 1.81% |
| 10 | Duplicate delivered order rows removed | 3,461 |
| 11 | Raw rows stamped in UTC | 102,224 |
| 12 | Night orders per user, free delivery / control | 0.7467 / 0.6501 (about 15% lift) |

## Key findings
- Night delivery loses money: ₹21.52 per order, while day orders earn ₹97.17.
- Every city has a negative night margin. Hyderabad (−₹52.14) and Gurugram (−₹50.65) are far worse than Mumbai (−₹9.41) and Bengaluru (−₹1.77).
- Night orders are smaller (₹475 against ₹575) and have a higher refund rate.
- Night on-time % is higher partly because the promise is 15 minutes against 10 in the day. Actual night delivery is slower, about 12.5 minutes against 9.1.
- Most night customers come back: 85.72% placed two or more night orders.
- Free delivery raised night orders per user by about 15%. The two groups ordered almost equally before launch.

## Recommendations
- Review night delivery in Hyderabad and Gurugram first.
- Measure contribution margin for each experiment group before expanding free delivery.

## Assumptions
- Refunds are not deducted from margin. Deducting them gives night −₹34.44 and day ₹86.76.
- The night store cost covers 16 stores over 56 nights, including store-nights with no orders.

## Files
- `zippto_mysql_workbench.sql`: import, cleaning and queries (MySQL 8)
- `zippto_queries.sql`: the same analysis for DuckDB
- `zippto_answers.md`: answers and queries
- `zippto_night_owl.pptx`: presentation
