#!/usr/bin/env python
import logging
import os
import pandas as pd
from datetime import date
from pathlib import Path
import re
from sqlalchemy import create_engine
import sys

# TODO: mostly copied form tools/dbf/*.py. Lots of duplicate code. Should
# probably DRY code out a a little.
logging.basicConfig(filename="csv.log", level=logging.DEBUG)
logger = logging.getLogger(__name__)


def csv_to_pd(csv_file):
    return pd.read_csv(csv_file).rename(
        columns=lambda x: re.sub(r'[\s()-]', '_', x.strip().upper())
    )


def run(csv_file, sql_file):
    logger.info(f'{csv_file}...')
    df = csv_to_pd(csv_file)
    engine = create_engine(f'sqlite:///{sql_file}')
    with engine.connect() as connection:
        df.to_sql(
            re.sub(r'[\s-]', '_', Path(csv_file).stem.lower()),
            con=connection,
            if_exists='replace',
            index=False
        )


if __name__ == '__main__':
    csv_files = []
    if len(sys.argv) > 1:
        csv_dir = sys.argv[1]
        try:
            csv_files = [
                f'{csv_dir}/{f}'
                for f in os.listdir(csv_dir)
                if Path(f).suffix.lower() == '.csv'
            ]
        except Exception as e:
            logger.info(f'error listing csv files: {e.message}')

        sql_file = f'csv_{date.today().strftime("%Y%m%d")}.db'
        try:
            sql_file = sys.argv[2]
        except Exception:
            pass
    if len(csv_files) == 0:
        logger.info('No files to import.')
        sys.exit()
    logger.info(f'importing {csv_files} to {sql_file}...')

    for fname in csv_files:
        run(fname, sql_file)
