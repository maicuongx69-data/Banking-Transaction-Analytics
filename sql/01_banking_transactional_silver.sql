create or replace table jda-k1.clean_banking_mc.banking_transactional as 
with 
dedup as(
  select * from jda-k1.raw_banking_mc.banking_transactional
  qualify row_number() over(partition by transaction_id order by transaction_date) = 1
),
currency_converted  as(
  select d.*,
  case when d.currency = "USD" then d.amount
  else d.amount * r.rate_to_usd end as ex_amount,
  case when d.currency = "USD" then d.credit_card_fees
  else d.credit_card_fees * r.rate_to_usd end as ex_credit_card_fees,
  case when d.currency = "USD" then d.insurance_fees
  else d.insurance_fees * r.rate_to_usd end as ex_insurance_fees,
  case when d.currency = "USD" then d.late_payment_amount
  else d.late_payment_amount * r.rate_to_usd end as ex_late_payment_amount,
  from dedup d
  left join jda-k1.clean_banking_mc.ref_fx_rate as r
  on d.transaction_date = r.rate_date
),
arrange as(
  select transaction_id,
      customer_id,
      transaction_date,
      transaction_type,
      product_category,
      product_subcategory,
      branch_city,
      branch_lat,
      branch_long,
      channel,
      currency,
      amount as original_amount,
      ex_amount as amount_usd,
      ex_credit_card_fees as credit_card_fees_usd,
      ex_insurance_fees as insurance_fees_usd,
      ex_late_payment_amount as late_payment_amount_usd,
      customer_score,
      monthly_income,
      customer_segment,
      recommended_offer
  from currency_converted
),
-- I. Detect statistical anomalies.KHÔNG loại outlier.
-- Outlier ở đây chỉ là statistical anomaly,
-- 1. Amount: IQR RIÊNG theo transaction_type
amount_bounds as(
  select distinct transaction_type,
  percentile_cont(amount_usd, 0.25) over(partition by transaction_type) as q1,
  percentile_cont(amount_usd, 0.75) over(partition by transaction_type) as q3,
  from arrange
  
),
-- 2. Cac cot phi: IQR chi tren phan KHAC 0 (phi khong applicable != gia tri thap)
fee_bounds as(
  select 
    (select distinct percentile_cont(credit_card_fees_usd, 0.25) over() from arrange where credit_card_fees_usd > 0) as ccf_q1,
    (select distinct percentile_cont(credit_card_fees_usd, 0.75) over() from arrange where credit_card_fees_usd > 0) as ccf_q3,
    (select distinct percentile_cont(insurance_fees_usd, 0.25) over() from arrange where insurance_fees_usd > 0) as if_q1,
    (select distinct percentile_cont(insurance_fees_usd, 0.75) over() from arrange where insurance_fees_usd > 0) as if_q3,
    (select distinct percentile_cont(late_payment_amount_usd, 0.25) over() from arrange where late_payment_amount_usd > 0) as lpa_q1,
    (select distinct percentile_cont(late_payment_amount_usd, 0.75) over() from arrange where late_payment_amount_usd > 0) as lpa_q3,
),
outlier_handled as(
  select a.*,
    case when a.amount_usd < ab.q1 - 1.5*(ab.q3 - ab.q1) 
         or a.amount_usd > ab.q3 + 1.5*(ab.q3 - ab.q1)
         then 1 else 0 end as is_amount_outlier,
  -- Dong fee = 0 khong bao gio bi flag - chi so sanh khi fee > 0
    case when a.credit_card_fees_usd > 0
         and (a.credit_card_fees_usd < fb.ccf_q1 - 1.5*(fb.ccf_q3 - fb.ccf_q1)
              or a.credit_card_fees_usd > fb.ccf_q3 + 1.5*(fb.ccf_q3 - fb.ccf_q1))
         then 1 else 0 end as is_credit_card_fee_outlier,
    case when a.insurance_fees_usd > 0
         and (a.insurance_fees_usd < fb.if_q1 - 1.5*(fb.if_q3 - fb.if_q1)
              or a.insurance_fees_usd > fb.if_q3 + 1.5*(fb.if_q3 - fb.if_q1))
         then 1 else 0 end as is_insurance_fee_outlier,
    case when a.late_payment_amount_usd > 0
         and (a.late_payment_amount_usd < fb.lpa_q1 - 1.5*(fb.lpa_q3 - fb.lpa_q1)
              or a.late_payment_amount_usd > fb.lpa_q3 + 1.5*(fb.lpa_q3 - fb.lpa_q1))
         then 1 else 0 end as is_late_payment_outlier,
  from arrange a
  left join amount_bounds ab
  on a.transaction_type = ab.transaction_type
  cross join fee_bounds fb 
),
-- II. Hard validation
-- 1. Transaction date phải nằm trong phạm vi dataset.
time_validated as(
  select *,
    case when date(transaction_date) > date("2025-05-31")
         or date(transaction_date) < date("2023-01-01")
         then 1 else 0 
    end as is_date_out_of_range
  from outlier_handled
),
-- 2. Segment phải phù hợp với income.
segment_validated as(
  select *,
    case when (customer_segment = "Low Income Segment" and (monthly_income >= 1000 and monthly_income < 3000))
         or (customer_segment = "Middle Income Segment" and (monthly_income >= 3000 and monthly_income < 7000))
         or (customer_segment = "High Income Segment" and monthly_income >= 7000 )
         then 0 else 1
    end as is_segment_out_of_income
  from time_validated
),
-- Chuẩn hóa nhãn TransactionType, Channel và tên BranchCity
labels_standardized as(
  select * except(transaction_type, channel, branch_city),

  case lower(trim(transaction_type)) 
      when 'deposit' then 'Deposit'
      when 'withdrawal' then 'Withdrawal'
      when 'transfer' then 'Transfer'
      when 'card payment' then 'Card Payment'
      when 'loan payment' then 'Loan Payment'
      when 'fee' then 'Fee'
      else concat("Unknown:", transaction_type) 
    end as transaction_type,

  case lower(trim(channel)) 
      when 'atm' then 'ATM'
      when 'branch' then 'Branch'
      when 'online' then 'Online'
      when 'mobile' then 'Mobile'
      else concat("Unknown:", channel) 
    end as channel,

  case lower(trim(branch_city)) 
      when 'madrid' then 'Madrid'
      when 'barcelona' then 'Barcelona'
      when 'valencia' then 'Valencia'
      when 'seville' then 'Seville'
      when 'bilbao' then 'Bilbao'
      when 'malaga' then 'Malaga'
      when 'murcia' then 'Murcia'
      when 'zaragoza' then 'Zaragoza'
      else concat("Unknown:", branch_city) 
    end as branch_city,
  from segment_validated
),
-- III. Silver
-- 1. Chỉ loại các record vi phạm HARD BUSINESS RULE.
-- 2. Statistical outlier vẫn được giữ lại.
silver as (
    select
        transaction_id,
        customer_id,
        transaction_date,
        transaction_type,
        product_category,
        product_subcategory,
        branch_city,
        branch_lat,
        branch_long,
        channel,
        currency,

        original_amount,
        amount_usd,

        credit_card_fees_usd,
        insurance_fees_usd,
        late_payment_amount_usd,

        customer_score,
        monthly_income,
        customer_segment,
        recommended_offer,

        -- Statistical anomaly flags
        is_amount_outlier,
        is_credit_card_fee_outlier,
        is_insurance_fee_outlier,
        is_late_payment_outlier

    from labels_standardized

    where is_date_out_of_range = 0
      and is_segment_out_of_income = 0
)

SELECT *
FROM silver;
