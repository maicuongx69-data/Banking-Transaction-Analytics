# %% [markdown]
# ## DATA PIPELINE

# %%
import pandas as pd
from google.cloud import bigquery
from google.oauth2 import service_account

# %%
# Doc file dữ liệu 
df = pd.read_excel("Banking_Transactional_Dataset.xlsx")
# Chuan hoa ten cot theo covention Bigquery
column_map = {
    "TransactionID": "transaction_id",
    "CustomerID": "customer_id",
    "TransactionDate": "transaction_date",
    "TransactionType": "transaction_type",
    "Amount": "amount",
    "ProductCategory": "product_category",
    "ProductSubcategory": "product_subcategory",
    "BranchCity": "branch_city",
    "BranchLat": "branch_lat",
    "BranchLong": "branch_long",
    "Channel": "channel",
    "Currency": "currency",
    "CreditCardFees": "credit_card_fees",
    "InsuranceFees": "insurance_fees",
    "LatePaymentAmount": "late_payment_amount",
    "CustomerScore": "customer_score",
    "MonthlyIncome": "monthly_income",
    "CustomerSegment": "customer_segment",
    "RecommendedOffer": "recommended_offer"
}
missing = set(df.columns) - set(column_map.keys())
if missing:
    print(f"Columns chưa được chuẩn hóa: {missing}")
df = df.rename(columns=column_map)
df.dtypes


# %%
# Tao JSON schema 
import json 
schema = []
for col, dtype in df.dtypes.items():
    if pd.api.types.is_integer_dtype(dtype):
        bq_type = "INTEGER"
    elif pd.api.types.is_float_dtype(dtype):
        bq_type = "FLOAT64"
    elif pd.api.types.is_bool_dtype(dtype):
        bq_type = "BOOLEAN"
    elif pd.api.types.is_datetime64_any_dtype(dtype):
        bq_type = "TIMESTAMP"
    else:
        bq_type = "STRING"
    schema.append({
        "name" : col,
        "type" : bq_type,
        "mode" : "NULLABLE"
    })
with open ("schema.json", "w") as f :
    json.dump(schema, f, indent=2)

# %%
# Thông tin kết nối BigQuery
project_id = "jda-k1"
dataset_id = "raw_banking_mc"
table_id = "banking_transactional"
table_ref = f"{project_id}.{dataset_id}.{table_id}"
key_path = r"D:\Big Project\jda-k1-2afad6d8f47e.json"

# Tạo client BigQuery
credentials = service_account.Credentials.from_service_account_file(key_path)
client = bigquery.Client(credentials=credentials, project=project_id)
# Tao ham load_to_bigquery để sử dụng lại cho các job tiếp theo
def load_to_bigquery(df, table_ref, job_config_schema, write_disposition):
    job_config = bigquery.LoadJobConfig(schema = job_config_schema,
    write_disposition = write_disposition)
    job = client.load_table_from_dataframe(df, table_ref, job_config=job_config)
    job.result()
    return job.output_rows
# Tạo job_config_schema
with open("schema.json", "r") as g:
    my_schema = json.load(g)
schema = [
        bigquery.SchemaField(
            field["name"],
            field["type"],
            mode=field["mode"]
        )
        for field in my_schema
    ]
# Load DATAFRAME vao Bigquery 
rows = load_to_bigquery(df, table_ref, schema, bigquery.WriteDisposition.WRITE_TRUNCATE
)
# Bước 6: Xác nhận
print(f"✅ Đã tải {rows} dòng vào bảng {table_ref}")


