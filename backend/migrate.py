"""Add versioned escalation tables to the existing database."""
import argparse

from dotenv import load_dotenv
from sqlalchemy import Column, Integer, MetaData, Table, insert, inspect, select, text

from .config import Settings
from .escalation_schema import metadata
from .store import Store


versions = Table('aura_schema_versions', MetaData(), Column('version', Integer, primary_key=True))


def upgrade(engine):
    with engine.begin() as db:
        if db.dialect.name == 'postgresql':
            db.execute(text('SELECT pg_advisory_xact_lock(83103201)'))
        versions.create(db, checkfirst=True)
        if db.scalar(select(versions.c.version).where(versions.c.version == 1)) is None:
            metadata.create_all(db)
            db.execute(insert(versions).values(version=1))
        if db.scalar(select(versions.c.version).where(versions.c.version == 2)) is None:
            columns = inspect(db).get_columns('escalation_preferences')
            if not any(column['name'] == 'panic_duration_minutes' for column in columns):
                db.execute(text('ALTER TABLE escalation_preferences ADD COLUMN '
                                'panic_duration_minutes INTEGER CHECK (panic_duration_minutes BETWEEN 1 AND 30)'))
            db.execute(insert(versions).values(version=2))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--env-file')
    args = parser.parse_args()
    if args.env_file:
        load_dotenv(args.env_file)
    settings = Settings.from_env()
    store = Store(settings.database_url, settings.tokens)
    try:
        upgrade(store.engine)
    finally:
        store.close()
