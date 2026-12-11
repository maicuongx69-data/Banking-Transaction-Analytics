SELECT
  customer_id,
  monthly_income,
  customer_segment,
  customer_score,
  recommended_offer
FROM clean_banking_mc.banking_transactional
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY customer_id
  ORDER BY transaction_date DESC
) = 1;
