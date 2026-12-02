"""merchant logo from Plaid, for the money tiles

Revision ID: 0013
Revises: 0012
"""

import sqlalchemy as sa

from alembic import op

revision = "0013"
down_revision = "0012"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("transactions", sa.Column("logo_url", sa.Text, nullable=True))
    # replay every bank's history on the next sync so old rows get their logo (upsert by id)
    op.execute("UPDATE bank_items SET cursor = NULL")


def downgrade() -> None:
    op.drop_column("transactions", "logo_url")
