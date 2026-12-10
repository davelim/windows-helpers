#!/usr/bin/env python
from dbfread import DBF, FieldParser
import logging
import os
import pandas as pd
from pathlib import Path
from sqlalchemy import create_engine
import sys


logging.basicConfig(filename="dbf.log", level=logging.DEBUG)
logger = logging.getLogger(__name__)


class SafeFieldParser(FieldParser):
    def parseN(self, field, data):
        try:
            # Attempt standard parsing
            return super().parseN(field, data)
        except ValueError:
            # Handle the 'b' literal error by returning 0, None, or
            # a cleaned version # data is the raw byte string (e.g., b'   ')
            cleaned_data = data.strip().replace(b'*', b'')
            logger.info(f'"cleaned" {field}: \'{data}\' -> \'{cleaned_data}\'')
            if not cleaned_data:
                logger.info(f'empty {field}: using 0')
                return 0  # Or return None for empty fields
            try:
                # Some DBF files store floats in integer fields
                return int(float(cleaned_data))
            except ValueError:
                logger.info(f'could not convert "cleaned" {field}: using 0')
                return 0


def dbf_to_pd(dbf_file):
    dbf_table = DBF(
        dbf_file,
        encoding='latin-1',
        parserclass=SafeFieldParser
    )

    combined_data = []
    for record in dbf_table.records:
        # print(f'{record}')
        record_dict = dict(record)
        record_dict['is_deleted'] = False
        combined_data.append(record_dict)

    for record in dbf_table.deleted:
        record_dict = dict(record)
        record_dict['is_deleted'] = True
        combined_data.append(record_dict)

    return pd.DataFrame(combined_data)


def run(dbf_file, sql_file):
    logger.info(f'{dbf_file}...')
    df = dbf_to_pd(dbf_file)
    engine = create_engine(f'sqlite:///{sql_file}')
    with engine.connect() as connection:
        df.to_sql(
            Path(dbf_file).stem.replace(" ", "").lower(),
            con=connection,
            if_exists='replace',
            index=False
        )


if __name__ == '__main__':
    # dbf_files = [
    #      'RECONCILE.DBF', 'BANK.DBF', 'TR.DBF', 'IMPLOG.DBF', 'SP.DBF'
    # ]
    # sql_file = 'checkbook.db'
    dbf_files = []
    if len(sys.argv) > 1:
        dbf_dir = sys.argv[1]
        try:
            dbf_files = [
                os.path.join(dbf_dir, f)
                for f in os.listdir(dbf_dir)
                if Path(f).suffix.lower() == '.dbf'
            ]
        except Exception as e:
            logger.info(f'error listing dbf files: {e.message}')

        sql_file = 'test.db'
        try:
            sql_file = sys.argv[2]
        except Exception:
            pass
        Path('sql_file').unlink(missing_ok=True)
    if len(dbf_files) == 0:
        logger.info('No files to import.')
        sys.exit()
    logger.info(f'importing {dbf_files} to {sql_file}...')

    for fname in dbf_files:
        run(fname, sql_file)
