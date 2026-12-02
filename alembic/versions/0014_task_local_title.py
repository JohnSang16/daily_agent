"""a synced task renamed in the app keeps its name (spec 25)

Revision ID: 0014
Revises: 0013
"""

import sqlalchemy as sa

from alembic import op

revision = "0014"
down_revision = "0013"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "tasks", sa.Column("locally_titled", sa.Boolean, nullable=False, server_default="0")
    )


def downgrade() -> None:
    op.drop_column("tasks", "locally_titled")
