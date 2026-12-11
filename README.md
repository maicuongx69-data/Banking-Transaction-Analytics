# Banking Transaction Analytics: Python → BigQuery → Power BI

Dự án phân tích giao dịch Retail Banking từ đầu đến cuối: nạp dữ liệu bằng Python, làm sạch bằng SQL trong BigQuery, dựng dashboard Power BI, kiểm toán chất lượng dữ liệu và phân khúc khách hàng bằng RFM.

![Dashboard overview](docs/dashboard_overview.png)

> Link dashboard / báo cáo: [Mở báo cáo Power BI](powerbi/Project_01.pbix) · Project Brief: [Project Brief Banking](docs/Project_Brief_Banking.html)


## Tóm tắt nhanh

- **Dữ liệu:** 20.000 giao dịch, 8.025 khách hàng, 01/2023 – 20/05/2025, một bảng phẳng 19 cột (EUR và USD).
- **Làm gì:** xây pipeline ELT, mô hình dữ liệu, bộ KPI, dashboard nhiều trang, phân khúc RFM 9 nhóm và bảng hành động.
- **Điểm khác biệt:** kiểm toán dữ liệu trước khi phân tích. Phát hiện thuộc tính khách hàng không ổn định và nhiều dấu hiệu dữ liệu mô phỏng, nên chỉ đưa ra kết luận ở những phần còn đứng vững.
- **Kết quả đáng chú ý:** 47,5% khách (Champion + Golden + Can't Lose) tạo 74,7% Amount; Mortgage + Loan chiếm 55% Amount dù chỉ ~40% số giao dịch.

## Mục lục

1. [Bài toán và dữ liệu](#1-bài-toán-và-dữ-liệu)
2. [Kiến trúc và mô hình dữ liệu](#2-kiến-trúc-và-mô-hình-dữ-liệu)
3. [Làm sạch dữ liệu](#3-làm-sạch-dữ-liệu)
4. [Dashboard](#4-dashboard)
5. [Kết quả chính](#5-kết-quả-chính)
6. [Kiểm toán dữ liệu](#6-kiểm-toán-dữ-liệu)
7. [Phân khúc RFM](#7-phân-khúc-rfm)
8. [Đề xuất hành động](#8-đề-xuất-hành-động)
9. [Phương pháp thống kê](#9-phương-pháp-thống-kê)
10. [Giới hạn](#10-giới-hạn)
11. [Cấu trúc repo](#11-cấu-trúc-repo)
12. [Đọc code ở đâu](#12-đọc-code-ở-đâu)
13. [Chạy lại](#13-chạy-lại)
14. [Kỹ năng thể hiện trong dự án](#14-kỹ-năng-thể-hiện-trong-dự-án)

## 1. Bài toán và dữ liệu

**Nguồn dữ liệu:** bộ dữ liệu giao dịch ngân hàng (Banking Transactional Dataset), [`Project_Files/dataset/Banking_Transactional_Dataset.xlsx`](Project_Files/dataset/Banking_Transactional_Dataset.xlsx). Dữ liệu không đưa vào repo.

Dữ liệu là **một bảng phẳng** (mỗi dòng là một giao dịch, thuộc tính khách hàng lặp lại trên từng dòng), gồm 19 cột:

| Nhóm | Cột |
|---|---|
| Định danh | TransactionID, CustomerID |
| Giao dịch | TransactionDate, TransactionType, Amount, Currency |
| Sản phẩm | ProductCategory, ProductSubcategory |
| Kênh và địa điểm | Channel, BranchCity, BranchLat, BranchLong |
| Phí | CreditCardFees, InsuranceFees, LatePaymentAmount |
| Khách hàng | CustomerScore, MonthlyIncome, CustomerSegment |
| Marketing | RecommendedOffer |

Dự án trả lời 4 nhóm câu hỏi:

1. Chân dung và phân khúc khách hàng
2. Hành vi giao dịch và kênh
3. Dòng tiền và doanh thu phí
4. Hiệu quả marketing / cross-sell

Khi kiểm tra, mình nhận thấy dữ liệu không đủ ổn định để trả lời mọi câu hỏi như thiết kế ban đầu. Vì vậy dự án chuyển trọng tâm sang **kiểm toán dữ liệu**, rồi chỉ kết luận ở những phần còn đứng vững (mục 5–8).

## 2. Kiến trúc và mô hình dữ liệu

```
File gốc (1 bảng phẳng, 19 cột)
   │  Python (pandas): ép kiểu, đổi tên cột snake_case
   ▼
BigQuery: raw_banking            (nạp nguyên trạng, chưa business-clean)
   │  SQL (1 chuỗi CTE): dedupe, missing, quy đổi USD, cờ outlier, chuẩn hóa nhãn
   ▼
BigQuery: clean_banking          (CREATE OR REPLACE TABLE, chạy 1 lần)
   │  Power BI (Import)
   ▼
Mô hình dữ liệu → Dashboard
```

**Mô hình trong Power BI:**

| Bảng | Quy mô | Vai trò |
|---|---|---|
| `fact_trans` | 20.000 dòng × 24 cột | Giao dịch đã làm sạch, kèm cờ outlier và `prev_segment` |
| `dim_date` | 882 dòng × 9 cột | Bảng ngày, nối với TransactionDate |
| `dim_cus` | 8.025 dòng × 5 cột | Chỉ số hành vi ở lần cuối giao dịch theo khách hàng (ngày đầu/cuối, số giao dịch, tổng Amount…) |
| `dim_branch` | 8 dòng × 3 cột | Thành phố chi nhánh và tọa độ |
| `RFM_Calc` | 8.025 dòng × 14 cột | Điểm R, F, M và RFM_Segment của từng khách |

Các bảng dim nối 1–nhiều vào `fact_trans`. Bảng tỷ giá `ref_fx_rate` (882 dòng) chỉ dùng trong BigQuery, không nối trong Power BI.

**Quyết định thiết kế:**
- **ELT thay vì ETL:** Python chỉ ép kiểu và nạp dữ liệu thô; toàn bộ logic nghiệp vụ nằm trong SQL để dễ kiểm tra và tái lập.
- **Chỉ gắn cờ outlier, không cắt hay loại bỏ**, vì giao dịch lớn có thể chính là khách giá trị cao.
- **Dữ liệu một lần, không chạy batch hằng ngày:** đây là dữ liệu lịch sử cố định.

## 3. Làm sạch dữ liệu

Toàn bộ thực hiện bằng SQL trong BigQuery (`raw_banking` → `clean_banking`):

1. Xử lý dữ liệu trùng (ROW_NUMBER / QUALIFY) và missing theo logic từng cột.
2. **Quy đổi tiền tệ:** dữ liệu có cả EUR và USD. Quy đổi Amount và các cột phí về USD theo tỷ giá ECB của đúng ngày giao dịch (bảng `ref_fx_rate`, nạp một lần), giữ cột Currency và Amount gốc để truy vết.
3. **Outlier:** kiểm tra sau khi đã quy đổi cùng đơn vị, gắn cờ theo IQR (Amount theo từng TransactionType; các cột phí chỉ tính trên giá trị > 0).
4. Kiểm tra tính hợp lý của mốc thời gian.
5. Kiểm tra CustomerSegment so với MonthlyIncome trên từng dòng theo các khoảng thu nhập xác định bằng tay.
6. Chuẩn hóa nhãn TransactionType, Channel và tên BranchCity.

## 4. Dashboard

| Trang | Nội dung |
|---|---|
| Overview | KPI tổng quan, xu hướng theo thời gian |
| Transaction Behavior | Số lượng và giá trị giao dịch theo tháng, kênh, thành phố |
| Product Value | Số giao dịch, Amount, ATV và đóng góp giá trị theo sản phẩm |
| Customer Segmentation.01| Phân phối theo Segment, Segment Transition Matrix, Customer Attribute Variance Rate |
| Customer Segmentation.02| Hiệu suất 9 nhóm RFM, ma trận R × F, khoảng cách giữa các giao dịch |
| Net Cash Flow & Fee| Cơ cấu TransactionType, doanh thu phí, LatePaymentAmount |
| Cross-sell Analysis | Cross-sell Index, cấu trúc RecommendedOffer |
| Recommendation | Bảng hành động theo nhóm RFM |
| Methodology & Data Quality | Phạm vi dữ liệu, kiểm tra tính ổn định, dấu hiệu mô phỏng, hiệu lực RFM, giới hạn, định nghĩa KPI |

Quy ước trình bày: tháng 05/2025 chỉ có dữ liệu đến ngày 20 nên được đánh dấu chưa đủ tháng; khi so sánh năm dùng cùng kỳ 01/01–20/05; các chỉ số có tooltip ghi tử số, mẫu số và công thức.

## 5. Kết quả chính

**Chân dung và phân khúc**
- CustomerSegment (Low/Middle/High Income) là nhãn theo giao dịch, không phải thuộc tính bền của khách. Cơ cấu theo Segment ổn định theo kỳ và Amount, tần suất, tỷ lệ trả trễ không khác nhau nhất quán giữa các Segment.
- ~79% khách (6.340 / 8.025) chỉ có 1–3 giao dịch; 5.848 khách (72,9%) có từ 2 giao dịch trở lên.

**Hành vi giao dịch và kênh**
- Khối lượng ổn định ~700 giao dịch và ~$3,8M mỗi tháng, không có xu hướng hay tính mùa vụ rõ rệt (dao động ±8% coi là nhiễu).
- 4 kênh đều ~25% giao dịch, không thấy Mobile/Online thay thế ATM/Branch.
- 8 thành phố đều ~12,5% giao dịch (2.432–2.564) và 12,1–12,9% Amount: không có điểm nóng hay khu vực hụt hơi.

**Sản phẩm**
- Mỗi sản phẩm chiếm ~20% số giao dịch nhưng % Amount là 30 / 25 / 20 / 15 / 10 (Mortgage / Loan / Credit Card / Checking / Savings). ATV trung bình $8,1K / $6,7K / $5,3K / $4,2K / $2,7K.
- Mortgage + Loan chiếm 55% Amount: **giá trị đến từ quy mô mỗi giao dịch, không phải tần suất.**

**Doanh thu phí**
- Tổng phí quan sát được ~$681K, chỉ 0,63% Amount: LatePaymentAmount 52,3% / Insurance Fees 31,3% / Credit Card Fees 16,4%.
- Credit Card Fees chỉ có ở Credit Card (4.082 giao dịch), Insurance Fees chỉ có ở Loan (3.998 giao dịch): phí là hệ quả của sản phẩm, không phản ánh hành vi khách.
- Loại giao dịch (6 loại) chia đều ~16,7% và độc lập với sản phẩm và quy mô, nên không tính dòng tiền ròng theo loại giao dịch.

**Cross-sell và offer**
- Cross-sell Index ≈ 2,01 sản phẩm/khách; 34% / 38% / 28% khách có 1 / 2 / 3+ sản phẩm. Số sản phẩm tăng theo số giao dịch của khách nên không coi nhóm khách một sản phẩm là cơ hội cross-sell.
- RecommendedOffer là bảng tra cứu theo (Segment × ProductCategory): 15/15 cặp chỉ có đúng 1 offer. Offer không chứa thông tin hành vi và không đánh giá được hiệu quả vì không có dữ liệu phản hồi.

## 6. Kiểm toán dữ liệu

- **Thuộc tính khách hàng không ổn định:** trong nhóm khách có từ 2 giao dịch trở lên, MonthlyIncome đổi giá trị ở 100% khách, CustomerScore 99,9%, RecommendedOffer 91,5%, CustomerSegment 79,8%. Các cột này được xử lý như nhãn theo giao dịch.
- **Tương quan Spearman:** MonthlyIncome của cùng một khách giữa 2 giao dịch liên tiếp có hệ số −0,006, gần như bằng 0. Ma trận chuyển Segment giữa 2 giao dịch liên tiếp cho các hàng gần giống nhau (~34/22/43), nên Segment không bền theo khách.
- **Kiểm định Chi-square:** tỷ lệ giao dịch có LatePaymentAmount theo Segment là ~16,6–17,2%, p = 0,72, chưa thấy chênh lệch đáng kể. Test chạy ở mức giao dịch (các giao dịch cùng khách không hoàn toàn độc lập).
- **Dấu hiệu dữ liệu mô phỏng:** sản phẩm, kênh, thành phố và loại giao dịch chia gần đều; tỷ trọng Amount theo sản phẩm đúng 30/25/20/15/10; mean ≈ median trong từng sản phẩm (nên chênh lệch mean–median toàn bộ đến từ việc trộn 5 sản phẩm, không phải outlier); số giao dịch mỗi khách khớp phân phối Poisson.
- **LatePaymentAmount** chỉ xuất hiện ở giao dịch Loan Payment (3.369 giao dịch), theo data dictionary là khoản phí bị tính do trả trễ. Vì vậy chỉ số trễ hạn phản ánh tỷ trọng Loan Payment, **không phải rủi ro tín dụng**, và % khách từng trễ tăng theo số giao dịch của họ.

Toàn bộ kết luận chỉ áp dụng cho dataset này.

## 7. Phân khúc RFM

- **Phạm vi:** toàn bộ 8.025 khách (kể cả khách chỉ có 1–2 giao dịch vì khách mới giao dịch lớn vẫn cần nhận diện). Ngày chốt 20/05/2025.
- **Điểm (1–4, 4 là tốt nhất):**
  - R: ≤ 90 ngày = 4; 91 ngày đến P50 (224 ngày) = 3; đến P75 = 2; xa hơn = 1.
  - F: 1 / 2 / 3 / 4+ giao dịch (bin cố định vì dữ liệu thưa).
  - M: tổng Amount quy đổi USD, chia 4 nhóm theo tứ phân vị (PERCENTILE.INC), không loại outlier (chỉ 1,45% khách đổi nhóm M nếu loại).
- **9 nhóm:** Champion, Golden, Normal, Upsell, One-time High-Value, Low Engagement, Can't Lose, At Risk, Inactive / Low-Value. Quy tắc gán kiểm tra từ trên xuống, khách khớp điều kiện đầu tiên thì dừng: [`rfm_outputs/rfm_segment_rules.csv`](outputs/rfm_outputs/rfm_segment_rules.csv).

**Kết quả:**
- Champion + Golden + Can't Lose = 47,5% khách nhưng 74,7% Amount.
- Can't Lose một mình chiếm 26,4% Amount nhưng đã im lặng hơn 224 ngày, trong khi khoảng cách trung vị giữa 2 giao dịch của họ ~117 ngày (toàn bộ khách: 154 ngày): nhóm ưu tiên win-back.
- Inactive / Low-Value chiếm 25,6% khách nhưng chỉ 8,8% Amount. Nhóm này đặt tên "Inactive", không dùng "Lost", vì chưa đủ bằng chứng khách đã rời bỏ.
- Giá trị đi theo **tần suất** chứ không theo recency (Value Index ≈ 0,4 / 0,8 / 1,2 / 1,8 cho F = 1 / 2 / 3 / 4+); một phần là cơ học vì nhiều giao dịch thì nhiều Amount.
- R ≤ 2 và F ≥ 3 = 14,0% khách (1.124) nhưng 20,0% Amount: tệp win-back.

**Kiểm tra hiệu lực RFM:** số giao dịch/khách khớp Poisson cắt 0 (λ ≈ 2,22; quan sát 27,2 / 30,3 / 21,6 / 20,9% so với kỳ vọng 27,0 / 30,0 / 22,2 / 20,8%). Backtest mốc 31/12/2024 (7.581 khách) cho thấy tỷ lệ quay lại ~30% ở mọi nhóm R, F, M (28–32%). **RFM mô tả hiện trạng, không dự báo được hành vi sau mốc cắt.**

## 8. Đề xuất hành động

Bảng hành động cho 9 nhóm RFM (quy mô, mục tiêu, hành động, lưu ý độ tin cậy): [`rfm_outputs/rfm_action_table.csv`](outputs/rfm_outputs/rfm_action_table.csv). 

Tất cả là **đề xuất ở mức giả thuyết**, vì dữ liệu không có phản hồi của khách với offer. Nhóm có n < 250 (Upsell, One-time High-Value, Low Engagement) có độ tin cậy thấp.


## 9. Phương pháp thống kê

- **Mô tả trước, kiểm định sau:** chỉ kiểm định khi kết quả mô tả còn mơ hồ. Khi chênh lệch rất nhỏ thì kết luận trực tiếp từ bảng tỷ lệ.
- Mẫu lớn (~20.000 dòng) thì chênh lệch rất nhỏ cũng dễ có p < 0,05, nên luôn báo cả độ lớn chênh lệch cùng p-value.
- Kiểm định chạy ở mức giao dịch; các giao dịch cùng khách không hoàn toàn độc lập.
- Khi chưa kiểm định chính thức, viết "chưa thấy chênh lệch đáng kể", không viết "không khác biệt".
- Công cụ: Chi-square (`chi2_contingency`), Spearman (`spearmanr`), Poisson cắt 0, backtest theo mốc cắt thời gian.

## 10. Giới hạn

- Dữ liệu là bảng phẳng, không có chi phí, số dư, danh mục sản phẩm đang nắm giữ, hay phản hồi với offer. ProductCategory là sản phẩm của giao dịch, không phải sản phẩm đang nắm giữ.
- Không có cột loại khách (cá nhân/doanh nghiệp) và mã chi nhánh (chỉ có BranchCity).
- Dữ liệu đến 20/05/2025, nên tháng 05/2025 chưa đủ và cần so sánh cùng kỳ; chưa đủ 3 năm để phân tích mùa vụ.
- ~79% khách chỉ có 1–3 giao dịch nên phân tích theo khách chỉ mang tính mô tả.
- LatePaymentAmount chỉ xuất hiện ở giao dịch Loan Payment, nên không phản ánh rủi ro tín dụng của khách.
- Không có cột loại khách (cá nhân hay doanh nghiệp) và không có mã chi nhánh (chỉ có BranchCity).
- Các thuộc tính khách hàng (MonthlyIncome, CustomerSegment, CustomerScore, RecommendedOffer) đổi giữa các giao dịch của cùng khách, nên được xử lý như nhãn theo giao dịch; bảng dim_cus chỉ giữ trạng thái ở giao dịch gần nhất của mỗi khách để quan sát tổng quan, không coi là thuộc tính cố định.
- Mọi đề xuất là giả thuyết, cần kiểm chứng bằng A/B test trên dữ liệu thật.
- Dữ liệu có dấu hiệu mô phỏng; mọi kết luận chỉ áp dụng cho dataset này.

## 11. Cấu trúc repo

```
├── README.md
├── docs/            Project brief, data dictionary, ảnh dashboard
├── etl/             Script Python nạp dữ liệu lên BigQuery
├── sql/             Chuỗi CTE tạo clean_banking và các query import Power BI phục vụ phân tích 
├── notebooks/       Kiểm tra dữ liệu, độ ổn định thuộc tính, kiểm định, backtest RFM
├── powerbi/         File .pbix 
└── outputs/         rfm_outputs, variance_rates.csv, segment_transition_matrix.csv
```

## 12. Đọc code ở đâu

| Nội dung | File |
|---|---|
| Nạp dữ liệu thô lên BigQuery | [`etl/etl_load_raw.py`](etl/etl_load_raw.py) |
| Chuẩn bị bảng tỷ giá tham chiếu | [`etl/ref_fx_rate.py`](etl/ref_fx_rate.py) |
| Làm sạch, tạo bảng (giao dịch & quy đổi tỷ giá (CTE)) mới | [`sql/01_banking_transactional_silver.sql`](sql/01_banking_transactional_silver.sql) |
| Import thông tin giao dịch gần nhất theo khách hàng vào Power Bi| [`sql/02_customer_latest_tx.sql`](sql/02_customer_latest_tx.sql) |
| Import toàn bộ dữ liệu giao dịch của khách hàng vào Power Bi | [`sql/03_transaction_analysis.sql`](sql/03_transaction_analysis.sql) |
| Lấy dữ liệu chi nhánh khách hàng thực hiện giao dịch vào Power Bi | [`sql/04_branch_location.sql`](sql/04_branch_location.sql) |
| Kiểm tra dữ liệu, độ ổn định thuộc tính & kiểm định thống kê | [`notebooks/data_check_and_stat_tests.ipynb`](notebooks/data_check_and_stat_tests.ipynb) |
| Backtest phân khúc RFM | [`notebooks/backtest.ipynb`](notebooks/backtest.ipynb) |

Notebook đã lưu sẵn kết quả chạy kiệm định, backtest: mở trực tiếp trên GitHub là đọc được, không cần chạy lại.

## 13. Chạy lại

1. Tạo project BigQuery và hai dataset `raw_banking`, `clean_banking`.
2. Thiết lập xác thực Google Cloud qua biến môi trường hoặc `gcloud auth application-default login` (không đưa file khóa vào repo).
3. Chạy các file trong `etl/` để nạp dữ liệu, rồi các file trong `sql/` theo thứ tự đánh số.
4. Mở file Power BI và trỏ nguồn dữ liệu vào `clean_banking`.

## 14. Kỹ năng thể hiện trong dự án

- Python (pandas, scipy)  
- BigQuery SQL (CTE, window function) · thiết kế ELT · mô hình dữ liệu (fact/dim) 
- Power BI (DAX, Power Query) 
- Kiểm định thống kê 
- Phân khúc RFM 
- Làm việc với dữ liệu tiền tệ và chuẩn hóa tỷ giá 
- Trình bày giới hạn dữ liệu và diễn giải thận trọng.

## Tác giả

Mai Cường · [Gmail: maicuongx69@gmail.com]
