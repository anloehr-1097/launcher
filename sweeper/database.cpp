#include "database.hpp"
#include <cstdlib>
#include <iostream>
#include <optional>
#include <sqlite3.h>
#include <sstream>

std::string serialize_experiment(const Experiment &exp) {
  std::ostringstream oss;
  for (auto it = exp.begin(); it != exp.end(); ++it) {
    if (it != exp.begin())
      oss << " ";
    oss << it->first << "=" << it->second;
  }
  return oss.str();
}

Experiment parse_config_string(const std::string &s) {
  Experiment exp;
  std::istringstream iss(s);
  std::string token;
  while (iss >> token) {
    auto eq = token.find('=');
    if (eq != std::string::npos) {
      exp[token.substr(0, eq)] = token.substr(eq + 1);
    }
  }
  return exp;
}

void create_database(const std::string &db_path) {
  sqlite3 *db;
  int rc = sqlite3_open(db_path.c_str(), &db);
  if (rc != SQLITE_OK) {
    std::cerr << "Cannot open database: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return;
  }

  char *err;

  rc = sqlite3_exec(db, "DROP TABLE IF EXISTS experiments;", nullptr, nullptr,
                    &err);
  if (rc != SQLITE_OK) {
    std::cerr << "SQL error: " << err << std::endl;
    sqlite3_free(err);
  }

  const char *sql = R"(
    CREATE TABLE experiments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      config TEXT NOT NULL UNIQUE,
      status TEXT DEFAULT 'open'
    );
  )";

  rc = sqlite3_exec(db, sql, nullptr, nullptr, &err);
  if (rc != SQLITE_OK) {
    std::cerr << "SQL error: " << err << std::endl;
    sqlite3_free(err);
  }

  sqlite3_close(db);
}

void insert_experiments(const std::string &db_path,
                        const ExperimentPool &pool) {
  sqlite3 *db;
  int rc = sqlite3_open(db_path.c_str(), &db);
  if (rc != SQLITE_OK) {
    std::cerr << "Cannot open database: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return;
  }

  sqlite3_exec(db, "BEGIN TRANSACTION;", nullptr, nullptr, nullptr);

  const char *sql = "INSERT OR IGNORE INTO experiments (config) VALUES (?1);";

  sqlite3_stmt *stmt;
  rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nullptr);
  if (rc != SQLITE_OK) {
    std::cerr << "Prepare error: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return;
  }

  for (const auto &exp : pool) {
    std::string s = serialize_experiment(exp);
    sqlite3_bind_text(stmt, 1, s.c_str(), -1, SQLITE_TRANSIENT);

    rc = sqlite3_step(stmt);
    if (rc != SQLITE_DONE) {
      std::cerr << "Insert error: " << sqlite3_errmsg(db) << std::endl;
    }
    sqlite3_reset(stmt);
  }

  sqlite3_finalize(stmt);
  sqlite3_exec(db, "COMMIT;", nullptr, nullptr, nullptr);
  sqlite3_close(db);
}

void update_experiment_status(const std::string &db_path,
                              const std::string &config,
                              const std::string &status) {
  sqlite3 *db;
  int rc = sqlite3_open(db_path.c_str(), &db);
  if (rc != SQLITE_OK) {
    std::cerr << "Cannot open database: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return;
  }

  Experiment exp = parse_config_string(config);
  std::string normalized = serialize_experiment(exp);

  const char *sql = "UPDATE experiments SET status = ?1 WHERE config = ?2;";

  sqlite3_stmt *stmt;
  rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nullptr);
  if (rc != SQLITE_OK) {
    std::cerr << "Prepare error: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return;
  }

  sqlite3_bind_text(stmt, 1, status.c_str(), -1, SQLITE_TRANSIENT);
  sqlite3_bind_text(stmt, 2, normalized.c_str(), -1, SQLITE_TRANSIENT);

  rc = sqlite3_step(stmt);
  if (rc != SQLITE_DONE) {
    std::cerr << "Update error: " << sqlite3_errmsg(db) << std::endl;
  } else if (sqlite3_changes(db) == 0) {
    std::cerr << "No experiment found matching: " << normalized << std::endl;
  } else {
    std::cout << "Updated to " << status << ": " << normalized << std::endl;
  }

  sqlite3_finalize(stmt);
  sqlite3_close(db);
}

ExperimentPool claim_random_experiments(const std::string &db_path,
                                        std::size_t count) {
  ExperimentPool pool;
  sqlite3 *db;
  int rc = sqlite3_open(db_path.c_str(), &db);
  if (rc != SQLITE_OK) {
    std::cerr << "Cannot open database: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return pool;
  }

  // Count open experiments
  sqlite3_stmt *stmt;
  rc = sqlite3_prepare_v2(
      db, "SELECT COUNT(*) FROM experiments WHERE status = 'open';", -1, &stmt,
      nullptr);
  if (rc != SQLITE_OK) {
    std::cerr << "Prepare error: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return pool;
  }

  rc = sqlite3_step(stmt);
  std::size_t num_open = static_cast<std::size_t>(sqlite3_column_int(stmt, 0));
  sqlite3_finalize(stmt);

  if (num_open == 0) {
    std::cout << "No open experiments.\n";
    sqlite3_close(db);
    return pool;
  }

  if (count > num_open)
    count = num_open;

  // Pick count random open experiments
  rc = sqlite3_prepare_v2(
      db,
      "SELECT config FROM experiments WHERE status = 'open' ORDER BY RANDOM() "
      "LIMIT ?1;",
      -1, &stmt, nullptr);
  if (rc != SQLITE_OK) {
    std::cerr << "Prepare error: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return pool;
  }

  sqlite3_bind_int64(stmt, 1, static_cast<sqlite3_int64>(count));

  std::vector<std::string> configs;
  while (sqlite3_step(stmt) == SQLITE_ROW) {
    std::string config =
        reinterpret_cast<const char *>(sqlite3_column_text(stmt, 0));
    configs.push_back(config);
    pool.push_back(parse_config_string(config));
  }
  sqlite3_finalize(stmt);

  // Update all claimed configs to 'running'
  sqlite3_exec(db, "BEGIN TRANSACTION;", nullptr, nullptr, nullptr);
  rc = sqlite3_prepare_v2(
      db, "UPDATE experiments SET status = 'running' WHERE config = ?1;", -1,
      &stmt, nullptr);
  if (rc == SQLITE_OK) {
    for (const auto &c : configs) {
      sqlite3_bind_text(stmt, 1, c.c_str(), -1, SQLITE_TRANSIENT);
      sqlite3_step(stmt);
      sqlite3_reset(stmt);
    }
    sqlite3_finalize(stmt);
  }
  sqlite3_exec(db, "COMMIT;", nullptr, nullptr, nullptr);

  sqlite3_close(db);
  return pool;
}

void get_db_status(const std::string &db_path) {
  sqlite3 *db;
  int rc = sqlite3_open(db_path.c_str(), &db);
  if (rc != SQLITE_OK) {
    std::cerr << "Cannot open database: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return;
  }

  // Count by status
  const char *count_sql =
      "SELECT status, COUNT(*) FROM experiments GROUP BY status ORDER BY "
      "CASE status WHEN 'open' THEN 0 WHEN 'running' THEN 1 WHEN 'done' THEN 2 "
      "END;";

  sqlite3_stmt *stmt;
  rc = sqlite3_prepare_v2(db, count_sql, -1, &stmt, nullptr);
  if (rc != SQLITE_OK) {
    std::cerr << "Prepare error: " << sqlite3_errmsg(db) << std::endl;
    sqlite3_close(db);
    return;
  }

  int total = 0;
  struct StatusCount {
    std::string status;
    int count;
  };
  std::vector<StatusCount> counts;

  while (sqlite3_step(stmt) == SQLITE_ROW) {
    std::string s =
        reinterpret_cast<const char *>(sqlite3_column_text(stmt, 0));
    int c = sqlite3_column_int(stmt, 1);
    counts.push_back({s, c});
    total += c;
  }
  sqlite3_finalize(stmt);

  std::cout << "\nDatabase: " << db_path << " (" << total << " experiments)\n";

  for (const auto &entry : {"open", "running", "done"}) {
    // Find matching count
    int cnt = 0;
    for (const auto &c : counts) {
      if (c.status == entry) {
        cnt = c.count;
        break;
      }
    }

    std::cout << "\n--- " << entry << " (" << cnt << ") ---\n";

    std::string sel = "SELECT config FROM experiments WHERE status = ?1 "
                      "ORDER BY id;";
    rc = sqlite3_prepare_v2(db, sel.c_str(), -1, &stmt, nullptr);
    if (rc != SQLITE_OK)
      continue;

    sqlite3_bind_text(stmt, 1, entry, -1, SQLITE_STATIC);

    while (sqlite3_step(stmt) == SQLITE_ROW) {
      std::string config =
          reinterpret_cast<const char *>(sqlite3_column_text(stmt, 0));
      std::cout << "  " << config << "\n";
    }
    sqlite3_finalize(stmt);
  }

  sqlite3_close(db);
}
