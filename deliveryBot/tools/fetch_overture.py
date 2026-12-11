"""Завантажує фрагмент карти з Overture Maps (дані OpenStreetMap) у parquet-файли.

Використання (з папки tools/, потрібні pyarrow і s3fs):
    python fetch_overture.py transportation segment id,subtype,class,names,geometry segments.parquet
    python fetch_overture.py buildings building id,class,subtype,names,height,num_floors,geometry buildings.parquet
    python fetch_overture.py base land_use id,subtype,class,geometry landuse.parquet
    python fetch_overture.py base water id,subtype,class,names,geometry water.parquet
Потім: python build_city.py
"""
import os, sys, time
import s3fs, pyarrow.dataset as ds, pyarrow.compute as pc, pyarrow.parquet as pq
R = "overturemaps-us-west-2/release/2026-11-18.0"
W, S, E, N = 28.445, 49.222, 28.495, 49.244
fs = s3fs.S3FileSystem(anon=True, client_kwargs={"region_name": "us-west-2"})
def grab(theme, typ, cols, out):
    t = time.time()
    d = ds.dataset(f"{R}/theme={theme}/type={typ}/", filesystem=fs, format="parquet")
    f = ((pc.field("bbox", "xmin") < E) & (pc.field("bbox", "xmax") > W) &
         (pc.field("bbox", "ymin") < N) & (pc.field("bbox", "ymax") > S))
    tbl = d.to_table(columns=cols, filter=f)
    pq.write_table(tbl, out)
    print(theme, typ, tbl.num_rows, f"{time.time()-t:.0f}s", flush=True)
grab(sys.argv[1], sys.argv[2], sys.argv[3].split(","), sys.argv[4])
