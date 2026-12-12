"""Завантажує фрагмент карти з Overture Maps (дані OpenStreetMap) у parquet-файли.

Використання (з папки tools/, потрібні pyarrow і s3fs):
    python fetch_overture.py transportation segment id,subtype,class,names,geometry segments.parquet
    python fetch_overture.py buildings building id,class,subtype,names,height,num_floors,geometry buildings.parquet
    python fetch_overture.py base land_use id,subtype,class,geometry landuse.parquet
    python fetch_overture.py base water id,subtype,class,names,geometry water.parquet
Потім: python build_city.py
"""
import argparse
import time

import pyarrow.compute as compute
import pyarrow.dataset as dataset
import pyarrow.parquet as parquet
import s3fs

RELEASE = "overturemaps-us-west-2/release/2026-11-18.0"
WEST, SOUTH, EAST, NORTH = 28.445, 49.222, 28.495, 49.244


def download_layer(theme, feature_type, columns, output_path):
    started_at = time.monotonic()
    filesystem = s3fs.S3FileSystem(
        anon=True,
        client_kwargs={"region_name": "us-west-2"},
    )
    layer = dataset.dataset(
        f"{RELEASE}/theme={theme}/type={feature_type}/",
        filesystem=filesystem,
        format="parquet",
    )
    intersects_area = (
        (compute.field("bbox", "xmin") < EAST)
        & (compute.field("bbox", "xmax") > WEST)
        & (compute.field("bbox", "ymin") < NORTH)
        & (compute.field("bbox", "ymax") > SOUTH)
    )
    table = layer.to_table(columns=columns, filter=intersects_area)
    parquet.write_table(table, output_path)
    elapsed = time.monotonic() - started_at
    print(theme, feature_type, table.num_rows, f"{elapsed:.0f}s", flush=True)


def main():
    parser = argparse.ArgumentParser(description="Завантажити шар карти Вінниці з Overture Maps.")
    parser.add_argument("theme")
    parser.add_argument("feature_type")
    parser.add_argument("columns", help="Назви колонок через кому")
    parser.add_argument("output_path")
    args = parser.parse_args()
    download_layer(args.theme, args.feature_type, args.columns.split(","), args.output_path)


if __name__ == "__main__":
    main()
