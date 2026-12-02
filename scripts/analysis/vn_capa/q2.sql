SELECT name FROM sys.columns WHERE object_id=OBJECT_ID('doi_vn_cost') AND name NOT LIKE '%AMT%' ORDER BY column_id
