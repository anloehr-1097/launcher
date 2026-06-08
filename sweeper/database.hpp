#pragma once

#include <map>
#include <string>
#include <vector>

using Experiment = std::map<std::string, std::string>;
using ExperimentPool = std::vector<Experiment>;

std::string serialize_experiment(const Experiment &exp);
Experiment parse_config_string(const std::string &s);

void create_database(const std::string &db_path);
void insert_experiments(const std::string &db_path,
                        const ExperimentPool &pool);
void update_experiment_status(const std::string &db_path,
                              const std::string &config,
                              const std::string &status);
ExperimentPool claim_random_experiments(const std::string &db_path,
                                        std::size_t count = 1);
void get_db_status(const std::string &db_path);
