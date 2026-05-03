import sqlite3

try:
    conn = sqlite3.connect("user_history.db")
    cursor = conn.cursor()
    cursor.execute("SELECT * FROM login_events")
    rows = cursor.fetchall()
    print(f"Total sessions in DB: {len(rows)}")
    for row in rows:
        print(row)
    conn.close()
except Exception as e:
    print(f"Error checking DB: {e}")
