"""Spec 23: income vs spend periods, frequent spend, largest purchases."""

from tests.test_banks import H, connect, sync
from tests.test_money_overview import CC, Plaid2, build, t


def flow_app(tmp_path):
    page = {
        "added": [
            # today is 2026-11-19
            t("f1", "a1", -400.00, "2026-11-14", "INCOME", name="Cox Automotive"),
            t("f2", "a1", -50.00, "2026-11-15", "INCOME", name="Zelle from Mom"),
            t("f3", "a1", 12.00, "2026-11-18", "FOOD_AND_DRINK", name="Chick-fil-A"),
            t("f4", "a1", 11.00, "2026-11-16", "FOOD_AND_DRINK", name="Chick-fil-A"),
            t("f5", "a1", 2.50, "2026-11-17", "TRANSPORTATION", name="MARTA"),
            t("f6", "a1", 2.50, "2026-11-18", "TRANSPORTATION", name="MARTA"),
            t("f7", "a1", 2.50, "2026-11-19", "TRANSPORTATION", name="MARTA"),
            t("f8", "a1", 190.00, "2026-11-13", "GENERAL_MERCHANDISE", name="Best Buy"),
            t("f9", "a1", -20.00, "2026-11-14", "GENERAL_MERCHANDISE", name="Best Buy"),  # refund
            t("f10", "a1", 500.00, "2026-11-15", "TRANSFER_OUT", name="To savings"),
            t("f11", "a1", 300.00, "2026-11-16", "LOAN_PAYMENTS", CC, name="Card payment"),
            t("f12", "a1", -400.00, "2026-10-31", "INCOME", name="Cox Automotive"),
            t("f13", "a1", 900.00, "2026-10-02", "TRAVEL", name="Delta"),
            t("f14", "a1", 60.00, "2025-06-01", "FOOD_AND_DRINK", name="Publix"),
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


def test_AC23_1_periods_per_range(tmp_path):
    c = flow_app(tmp_path)
    get = lambda d: c.get("/money/flow", headers=H, params={"days": d}).json()  # noqa: E731
    w = get(7)["periods"]
    assert len(w) == 6 and w[-1]["start"] == "2026-11-13" and w[-1]["end"] == "2026-11-19"
    m = get(30)["periods"]
    assert [p["label"] for p in m] == ["jun", "jul", "aug", "sep", "oct", "nov"]
    q = get(90)["periods"]
    assert [p["label"] for p in q] == ["q1", "q2", "q3", "q4"] and q[-1]["start"] == "2026-10-01"
    y = get(0)["periods"]
    assert [p["label"] for p in y] == ["2025", "2026"]
    assert c.get("/money/flow", headers=H, params={"days": 14}).status_code == 422


def test_AC23_2_income_spend_sources_and_categories(tmp_path):
    c = flow_app(tmp_path)
    now = c.get("/money/flow", headers=H, params={"days": 7}).json()["periods"][-1]
    assert now["income_cents"] == 45000
    # 12 + 11 + 7.50 marta + 190 best buy - 20 refund; transfers and the card payment never count
    assert now["spend_cents"] == 20050
    assert now["income_sources"] == [
        {"name": "Cox Automotive", "cents": 40000},
        {"name": "Zelle from Mom", "cents": 5000},
    ]
    assert now["categories"][0] == {"category": "GENERAL_MERCHANDISE", "cents": 17000}
    oct_ = c.get("/money/flow", headers=H, params={"days": 30}).json()["periods"][-2]
    assert oct_["income_cents"] == 40000 and oct_["spend_cents"] == 90000


def test_AC23_3_frequent_and_largest(tmp_path):
    c = flow_app(tmp_path)
    j = c.get("/money/flow", headers=H, params={"days": 30}).json()
    assert j["frequent"] == [
        {"merchant": "MARTA", "count": 3, "total_cents": 750, "average_cents": 250},
        {"merchant": "Chick-fil-A", "count": 2, "total_cents": 2300, "average_cents": 1150},
    ]
    assert [x["merchant"] for x in j["largest"]] == ["Best Buy", "Chick-fil-A", "Chick-fil-A"]
    assert j["largest"][0] == {
        "merchant": "Best Buy",
        "date": "2026-11-13",
        "category": "GENERAL_MERCHANDISE",
        "amount_cents": 19000,
    }
    all_ = c.get("/money/flow", headers=H, params={"days": 0}).json()
    assert all_["largest"][0]["merchant"] == "Delta"
