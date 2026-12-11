# %%
## Load REFERENCE RATES into BigQuery
# %%
import pandas as pd
from google.cloud import bigquery
from google.oauth2 import service_account
# %%
# Doc file
df_raw = pd.read_csv("usd_eur_2023_2025.csv")
# Ep kieu du lieu 
df_raw["rate_date"] = pd.to_datetime(df_raw["rate_date"], dayfirst=True, errors="coerce")
df_raw["usd/eur"] = pd.to_numeric(df_raw["usd/eur"], errors="coerce").astype(float)
# Xử lý tỷ giá không có thông tinh từ 01/01/2023 đến 31/05/2025
calendar = pd.DataFrame({"rate_date": pd.date_range(start="2023-01-01", end="2025-05-31", freq="D")})
df = pd.merge(calendar, df_raw, on="rate_date", how="left")
# Sắp xếp dữ liệu tăng dần theo ngày 
df = df.sort_values("rate_date")
# ffill(): Điền giá trị ngày hôm trước cho T7, CN
# bfill(): Lấy giá trị ngày liền sau điền cho ngày đầu tiên nếu ngày đó bị trống
df = df.ffill().bfill()
# Chuan hoa ten cot
column_map = {
    "rate_date":"rate_date",
    "usd/eur" : "rate_to_usd"
}
df = df.rename(columns=column_map)
# %%
# Tao Json schema 
import json
dt = df.dtypes
rf_sch = []
for col, dtype in dt.items():
    if pd.api.types.is_datetime64_any_dtype(dtype):
        bq_dtype = "TIMESTAMP"
    else:
        bq_dtype = "FLOAT64"
    rf_sch.append({
        "name" : col,
        "type" : bq_dtype,
        "mode" : "NULLABLE"
    })
with open("rf_sch.json", "w") as f:
    json.dump(rf_sch, f, indent=2)
# %%
# Thông tin kết nối BigQuery
project_id = "jda-k1"
dataset_id = "clean_banking_mc"
table_id = "ref_fx_rate"
table_ref = f"{project_id}.{dataset_id}.{table_id}"
key_path = r"D:\Big Project\jda-k1-2afad6d8f47e.json"
# Tạo client BigQuery
credentials = service_account.Credentials.from_service_account_file(key_path)
client = bigquery.Client(credentials=credentials, project=project_id)
# %%
# Tạo job_config_schema
with open("rf_sch.json", "r") as g:
    my_schema = json.load(g)
schema = [
    bigquery.SchemaField(
        field["name"],
        field["type"],
        mode=field["mode"]
    ) for field in my_schema
]
# %%
# Load DATAFRAME vao Bigquery 
from etl_load_raw import load_to_bigquery
rows = load_to_bigquery(df, table_ref, schema, bigquery.WriteDisposition.WRITE_TRUNCATE)
# Xác nhận
print(f"✅ Đã tải {rows} dòng vào bảng {table_ref}")
# %%    
