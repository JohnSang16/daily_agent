from sqlalchemy import inspect, text

from tests.test_banks import FakePlaid, H, build, connect, sync

CC = "LOAN_PAYMENTS_CREDIT_CARD_PAYMENT"


def t(id, acct, amount, d, cat, detail=None, name="Shop", logo=None):
    return {
        "logo_url": logo,
        "transaction_id": id,
        "account_id": acct,
        "amount": amount,
        "date": d,
        "name": name,
        "merchant_name": name,
        "pending": False,
        "pending_transaction_id": None,
        "personal_finance_category": {"primary": cat, "detailed": detail or cat},
    }


class Plaid2(FakePlaid):
    def accounts(self, access_token):
        return (
            "ins_1",
            "First Bank",
            [
                {
                    "account_id": "a1",
                    "name": "Checking",
                    "mask": "0000",
                    "type": "depository",
                    "subtype": "checking",
                    "balances": {"current": 1234.56},
                },
                {
                    "account_id": "a2",
                    "name": "Card",
                    "mask": "2222",
                    "type": "credit",
                    "subtype": "credit card",
                    "balances": {"current": 300.0},
                },
                {
                    "account_id": "a3",
                    "name": "Savings",
                    "mask": "1111",
                    "type": "depository",
                    "subtype": "savings",
                    "balances": {"current": 5000.0},
                },
                {
                    "account_id": "a4",
                    "name": "Brokerage",
                    "mask": "4444",
                    "type": "investment",
                    "subtype": "brokerage",
                    "balances": {"current": 20000.0},
                },
            ],
        )


PAGE = {
    "added": [
        # October
        t("o1", "a1", -2000.00, "2026-10-15", "INCOME", name="Paycheck"),
        t("o2", "a1", 100.00, "2026-10-10", "FOOD_AND_DRINK"),
        t("o3", "a1", 500.00, "2026-10-12", "TRANSFER_OUT"),
        t("o4", "a2", -500.00, "2026-10-12", "TRANSFER_IN"),
        t("o5", "a1", 300.00, "2026-10-20", "LOAN_PAYMENTS", CC, name="Card payment"),
        t("o6", "a2", -300.00, "2026-10-20", "LOAN_PAYMENTS", CC, name="Card payment"),
        # November
        t("n1", "a1", -2100.00, "2026-11-05", "INCOME", name="Paycheck"),
        t("n2", "a2", 40.00, "2026-11-06", "FOOD_AND_DRINK"),
        t("n3", "a2", 60.00, "2026-11-07", "GENERAL_MERCHANDISE"),
        t("n4", "a2", -20.00, "2026-11-08", "GENERAL_MERCHANDISE", name="Refund"),
        t("n5", "a1", 30.00, "2026-11-09", "TRANSPORTATION"),
    ],
    "modified": [],
    "removed": [],
    "next_cursor": "c",
    "has_more": False,
}


def ready(tmp_path):
    app, c = build(tmp_path, Plaid2([PAGE]))
    connect(c)
    sync(app)
    return app, c


def test_summary_by_month_skips_transfers_and_card_payments(tmp_path):
    app, c = ready(tmp_path)
    j = c.get("/money/summary?months=6", headers=H).json()
    by = {m["month"]: m for m in j["months"]}
    assert [m["month"] for m in j["months"]] == [
        "2026-06",
        "2026-07",
        "2026-08",
        "2026-09",
        "2026-10",
        "2026-11",
    ]
    assert by["2026-06"] == {"month": "2026-06", "income_cents": 0, "spend_cents": 0}
    assert by["2026-10"]["income_cents"] == 200000 and by["2026-10"]["spend_cents"] == 10000
    # november: 40 food + (60 - 20 refund) merchandise + 30 transport
    assert by["2026-11"]["income_cents"] == 210000 and by["2026-11"]["spend_cents"] == 11000
    assert j["this_month"] == {
        "month": "2026-11",
        "income_cents": 210000,
        "spend_cents": 11000,
        "net_cents": 199000,
    }


def test_categories_this_month_sorted_largest_first(tmp_path):
    app, c = ready(tmp_path)
    cats = c.get("/money/summary", headers=H).json()["categories"]
    assert [(x["category"], x["spend_cents"]) for x in cats] == [
        ("FOOD_AND_DRINK", 4000),
        ("GENERAL_MERCHANDISE", 4000),
        ("TRANSPORTATION", 3000),
    ]


def test_category_days_widens_the_window_past_the_calendar_month(tmp_path):
    """The app's category donut follows the range picker (7D/1M/3M/1Y/ALL), not always just the
    current calendar month, so a wide enough window pulls in october's food purchase too."""
    app, c = ready(tmp_path)
    cats = c.get("/money/summary", headers=H, params={"category_days": 45}).json()["categories"]
    by = {x["category"]: x["spend_cents"] for x in cats}
    assert by["FOOD_AND_DRINK"] == 14000  # oct 100 + nov 40
    assert by["GENERAL_MERCHANDISE"] == 4000 and by["TRANSPORTATION"] == 3000


def test_a_disabled_account_leaves_the_totals(tmp_path):
    app, c = ready(tmp_path)
    card = next(a for a in c.get("/banks", headers=H).json()["accounts"] if a["nickname"] == "Card")
    c.patch(f"/banks/accounts/{card['id']}", headers=H, json={"enabled": False})
    assert c.get("/money/summary", headers=H).json()["this_month"]["spend_cents"] == 3000


def test_budgets_show_spent_this_month(tmp_path):
    """The whole calendar month counts, even for a budget created today (it read $0/$limit)."""
    app, c = ready(tmp_path)
    assert (
        c.put("/budgets/FOOD_AND_DRINK", headers=H, json={"limit_cents": 5000}).status_code == 200
    )
    assert c.put("/budgets/TOTAL", headers=H, json={"limit_cents": 20000}).status_code == 200
    b = {x["category"]: x for x in c.get("/budgets", headers=H).json()}
    assert b["FOOD_AND_DRINK"]["spent_cents"] == 4000 and b["FOOD_AND_DRINK"]["limit_cents"] == 5000
    assert b["TOTAL"]["spent_cents"] == 11000
    assert c.delete("/budgets/FOOD_AND_DRINK", headers=H).status_code == 200
    assert [x["category"] for x in c.get("/budgets", headers=H).json()] == ["TOTAL"]


def test_budget_input_is_validated(tmp_path):
    app, c = build(tmp_path)
    assert c.put("/budgets/FOOD_AND_DRINK", headers=H, json={"limit_cents": 0}).status_code == 422
    assert c.put("/budgets/FOOD_AND_DRINK", headers=H, json={"limit_cents": -5}).status_code == 422
    assert c.put("/budgets/food drink!", headers=H, json={"limit_cents": 100}).status_code == 422
    assert c.delete("/budgets/NOPE", headers=H).status_code == 404


def test_banks_list_has_balances_and_kinds(tmp_path):
    app, c = ready(tmp_path)
    a = {x["nickname"]: x for x in c.get("/banks", headers=H).json()["accounts"]}
    assert a["Checking"]["balance_cents"] == 123456 and a["Checking"]["kind"] == "depository"
    assert a["Card"]["balance_cents"] == 30000 and a["Card"]["kind"] == "credit"


def test_income_log_is_paychecks_only_newest_first(tmp_path):
    app, c = ready(tmp_path)
    rows = c.get("/transactions?kind=income&limit=50", headers=H).json()["transactions"]
    assert [(r["date"], r["amount"]) for r in rows] == [
        ("2026-11-05", "+2100.00"),
        ("2026-10-15", "+2000.00"),
    ]


def test_spend_filter_excludes_internal_moves(tmp_path):
    app, c = ready(tmp_path)
    rows = c.get("/transactions?kind=spend&limit=50", headers=H).json()["transactions"]
    cats = {r["category"] for r in rows}
    assert "TRANSFER_OUT" not in cats and "INCOME" not in cats and len(rows) == 4


def test_new_endpoints_need_the_token(tmp_path):
    app, c = build(tmp_path)
    for method, url in [
        ("get", "/money/summary"),
        ("get", "/budgets"),
        ("put", "/budgets/TOTAL"),
        ("delete", "/budgets/TOTAL"),
    ]:
        assert c.request(method.upper(), url, json={"limit_cents": 100}).status_code == 401, url


def test_migration_adds_the_new_columns_and_table(tmp_path):
    import subprocess
    import sys

    from sqlalchemy import create_engine

    url = f"sqlite:///{tmp_path}/m.db"
    env = {"DATABASE_URL": url, "API_TOKEN": "x", "PATH": "/usr/bin:/bin"}
    r = subprocess.run(
        [sys.executable, "-m", "alembic", "upgrade", "head"],
        capture_output=True,
        text=True,
        env=env,
    )
    assert r.returncode == 0, r.stderr
    insp = inspect(create_engine(url))
    assert {"budgets", "savings_goals"} <= set(insp.get_table_names())
    assert {"type", "balance_cents"} <= {c["name"] for c in insp.get_columns("bank_accounts")}
    assert "category_detail" in {c["name"] for c in insp.get_columns("transactions")}
    assert text  # keep the import used


def test_holdings_group_cash_savings_invested_and_what_is_owed(tmp_path):
    app, c = ready(tmp_path)
    h = c.get("/money/summary", headers=H).json()["holdings"]
    assert h == {
        "cash_cents": 123456,
        "savings_cents": 500000,
        "invested_cents": 2000000,
        "credit_owed_cents": 30000,
        "loans_owed_cents": 0,
        "net_cents": 123456 + 500000 + 2000000 - 30000,
    }


def test_a_disabled_account_leaves_the_holdings(tmp_path):
    app, c = ready(tmp_path)
    inv = next(
        a for a in c.get("/banks", headers=H).json()["accounts"] if a["nickname"] == "Brokerage"
    )
    c.patch(f"/banks/accounts/{inv['id']}", headers=H, json={"enabled": False})
    assert c.get("/money/summary", headers=H).json()["holdings"]["invested_cents"] == 0


def test_daily_is_a_running_total_through_today_with_gaps_carried_forward(tmp_path):
    app, c = ready(tmp_path)
    daily = c.get("/money/summary", headers=H).json()["daily"]
    assert len(daily) == 19  # november 1 through 19
    assert daily[0] == {"date": "2026-11-01", "cumulative_spend_cents": 0}
    by = {d["date"]: d["cumulative_spend_cents"] for d in daily}
    assert by["2026-11-06"] == 4000  # 40 food
    assert by["2026-11-07"] == 10000  # +60 merchandise
    assert by["2026-11-08"] == 8000  # -20 refund
    assert by["2026-11-09"] == 11000  # +30 transport
    assert by["2026-11-15"] == 11000  # no activity that day: carries the prior total forward
    assert daily[-1] == {"date": "2026-11-19", "cumulative_spend_cents": 11000}
    this_month = c.get("/money/summary", headers=H).json()["this_month"]
    assert daily[-1]["cumulative_spend_cents"] == this_month["spend_cents"]


def test_daily_days_anchors_a_rolling_window_instead_of_the_calendar_month(tmp_path):
    """The app's 7D/1M chart needs a window that isn't reset by the calendar month, e.g. on
    nov 19 a 7 day window starts nov 13, inside the same month here but not pinned to day 1."""
    app, c = ready(tmp_path)
    daily = c.get("/money/summary", headers=H, params={"daily_days": 7}).json()["daily"]
    assert len(daily) == 7
    assert daily[0]["date"] == "2026-11-13"
    # all of this fixture's spend lands by nov 9, so a window starting nov 13 sees none of it
    assert daily[-1] == {"date": "2026-11-19", "cumulative_spend_cents": 0}


def test_daily_excludes_transfers_and_card_payments(tmp_path):
    page = {
        "added": [
            t("y1", "a1", 2000.00, "2026-11-01", "TRANSFER_OUT"),
            t("y2", "a2", -2000.00, "2026-11-01", "TRANSFER_IN"),
            t("y3", "a1", 300.00, "2026-11-01", "LOAN_PAYMENTS", CC, name="Card payment"),
            t("y4", "a2", -300.00, "2026-11-01", "LOAN_PAYMENTS", CC, name="Card payment"),
            t("y5", "a1", 1000.00, "2026-11-01", "FOOD_AND_DRINK"),
        ],
        "modified": [],
        "removed": [],
        "next_cursor": "c",
        "has_more": False,
    }
    app, c = build(tmp_path, Plaid2([page]))
    connect(c)
    sync(app)
    daily = c.get("/money/summary", headers=H).json()["daily"]
    assert daily[0] == {"date": "2026-11-01", "cumulative_spend_cents": 100000}


def recurring_app(tmp_path):
    page = {
        "added": [
            t("r1", "a2", 15.49, "2026-09-03", "ENTERTAINMENT", name="Netflix"),
            t("r2", "a2", 15.49, "2026-10-03", "ENTERTAINMENT", name="Netflix"),
            t("r3", "a2", 15.49, "2026-11-03", "ENTERTAINMENT", name="Netflix", logo=LOGO),
            t("r13", "a2", 30.00, "2026-09-05", "PERSONAL_CARE", name="Hair salon"),
            t("r14", "a2", 30.00, "2026-10-05", "PERSONAL_CARE", name="Hair salon"),
            t("r15", "a2", 11.81, "2026-10-08", "FOOD_AND_DRINK", name="Cook Out"),
            t("r16", "a2", 11.81, "2026-11-08", "FOOD_AND_DRINK", name="Cook Out"),
            t("r17", "a2", 25.00, "2026-08-28", "GENERAL_SERVICES", name="Supabase"),
            t("r18", "a2", 25.00, "2026-09-28", "GENERAL_SERVICES", name="Supabase"),
            t("r19", "a2", 20.00, "2026-10-12", "GENERAL_SERVICES", name="Claude"),
            t("r20", "a2", 20.00, "2026-11-12", "GENERAL_SERVICES", name="Claude"),
            t("r4", "a1", 640.00, "2026-10-01", "RENT_AND_UTILITIES", name="Rent"),
            t("r5", "a1", 650.00, "2026-11-01", "RENT_AND_UTILITIES", name="Rent"),
            t("r6", "a1", 40.00, "2026-10-10", "FOOD_AND_DRINK", name="Publix"),
            t("r7", "a1", 95.00, "2026-11-10", "FOOD_AND_DRINK", name="Publix"),
            t("r8", "a1", 300.00, "2026-11-12", "GENERAL_MERCHANDISE", name="Best Buy"),
            t("r9", "a1", 200.00, "2026-10-04", "TRANSFER_OUT", name="To savings"),
            t("r10", "a1", 200.00, "2026-11-04", "TRANSFER_OUT", name="To savings"),
            t("r11", "a1", -2000.00, "2026-10-15", "INCOME", name="Paycheck"),
            t("r12", "a1", -2000.00, "2026-11-15", "INCOME", name="Paycheck"),
        ],
        "modified": [],
        "removed": [],
        "next_cursor": "c",
        "has_more": False,
    }
    app, c = build(tmp_path, Plaid2([page]))
    connect(c)
    sync(app)
    return c


LOGO = "https://plaid-merchant-logos.plaid.com/netflix.png"


def test_recurring_finds_repeat_charges_at_a_steady_amount(tmp_path):
    c = recurring_app(tmp_path)
    j = c.get("/money/recurring", headers=H).json()
    by = {i["merchant"]: i for i in j["items"]}
    # publix swings too much, best buy happened once, transfers and paychecks are not bills
    # restaurants and salons are never subscriptions, supabase stopped charging (cancelled)
    assert set(by) == {"Netflix", "Rent", "Claude"}
    assert by["Netflix"] == {
        "merchant": "Netflix",
        "amount_cents": 1549,
        "category": "ENTERTAINMENT",
        "last_date": "2026-11-03",
        "next_date": "2026-12-03",
        "paid_this_month": True,
        "logo_url": LOGO,
    }
    assert by["Rent"]["amount_cents"] == 65000  # the latest amount
    assert by["Rent"]["next_date"] == "2026-12-01"
    assert by["Rent"]["logo_url"] is None
    assert by["Claude"]["next_date"] == "2026-12-12"
    assert j["monthly_cents"] == 1549 + 65000 + 2000
    # soonest next first
    assert [i["merchant"] for i in j["items"]] == ["Rent", "Netflix", "Claude"]


def test_recurring_is_empty_without_history(tmp_path):
    app, c = ready(tmp_path)
    assert c.get("/money/recurring", headers=H).json() == {"items": [], "monthly_cents": 0}
