#include "database.hpp"
#include "yaml-cpp/node/detail/iterator_fwd.h"
#include "yaml-cpp/node/node.h"
#include "yaml-cpp/node/parse.h"
#include "yaml-cpp/yaml.h"
#include <cstddef>
#include <cstdlib>
#include <ctime>
#include <filesystem>
#include <iostream>

class ConfigReader {
  // make sure the refernce passed to the constructor survives the constructor
  std::filesystem::path &config_path;
  YAML::Node yaml;

public:
  ConfigReader(std::filesystem::path &config_path) : config_path(config_path) {
    yaml = YAML::LoadFile(config_path.string());
  };
  void print() {
    std::cout << "Yaml with : " << yaml.size() << " dimensions:" << std::endl;
    std::cout << yaml << std::endl;
  }

  ExperimentPool build_grid() {
    std::vector<Experiment> experiment_pool;

    // Collect keys and their possible values
    std::vector<std::string> keys;
    std::vector<std::vector<std::string>> all_values;
    unsigned int total_combinations = 1;

    for (YAML::const_iterator it = yaml.begin(); it != yaml.end(); ++it) {
      std::string key = it->first.as<std::string>();
      YAML::Node val = it->second;
      keys.push_back(key);

      std::vector<std::string> vals;
      if (val.IsScalar()) {
        vals.push_back(val.as<std::string>());
      } else if (val.IsSequence()) {
        for (std::size_t i = 0; i < val.size(); ++i) {
          vals.push_back(val[i].as<std::string>());
        }
      }
      total_combinations *= vals.size();
      all_values.push_back(vals);
    }

    // Generate grid via mixed-radix counting
    std::vector<std::size_t> indices(keys.size(), 0);
    for (std::size_t i = 0; i < total_combinations; ++i) {
      Experiment exp;
      for (std::size_t j = 0; j < keys.size(); ++j) {
        exp[keys[j]] = all_values[j][indices[j]];
      }
      experiment_pool.push_back(exp);

      // increment indices (carry propagation)
      for (std::size_t j = keys.size(); j-- > 0;) {
        indices[j]++;
        if (indices[j] < all_values[j].size())
          break;
        indices[j] = 0;
      }
    }

    return experiment_pool;
  };
};

void print_experiment_pool(const ExperimentPool &pool) {
  std::cout << "\nExperiment pool (" << pool.size() << " experiments):\n";
  for (std::size_t i = 0; i < pool.size(); ++i) {
    std::cout << "  [" << i << "] ";
    for (const auto &[key, val] : pool[i]) {
      std::cout << key << "=" << val << " ";
    }
    std::cout << "\n";
  }
}

void experiment_pool_to_stdout(const ExperimentPool &pool) {
  for (std::size_t i = 0; i < pool.size(); ++i) {
    for (const auto &[key, val] : pool[i]) {
      std::cout << key << "=" << val << " ";
    }
    std::cout << "\n";
  }
}

void print_experiment(const Experiment &exp) {
  std::cout << "Experiment: " << std::endl;
  for (auto [k, v] : exp) {
    std::cout << k << ": " << v << std::endl;
  }
}

int main(int argc, char *argv[]) {

  std::string fpath_candidate =
      "/Users/anlhr/Projects/launcher/sweeper/config.yaml";

  std::srand(std::time(nullptr));

  if (argc < 3) {
    std::cout << "Usage:\n";
    std::cout << "  " << argv[0] << " <yaml> generate\n";
    std::cout << "  " << argv[0]
              << " <yaml> update \"<config_string>\" <open|running|done>\n";
    std::cout << "  " << argv[0] << " <yaml> select\n";
    std::cout << "  " << argv[0] << " <yaml> experiment-status\n";
    std::cout << "  " << argv[0] << " <yaml> select\n";
    exit(1);
  }
  fpath_candidate = argv[1];
  std::string cmd = argv[2];

  auto fp = std::filesystem::path(fpath_candidate);
  if (!std::filesystem::exists(fp)) {
    std::cerr << "Filepath " << fpath_candidate << " does not exist. Exiting."
              << std::endl;
    exit(1);
  };

  if (cmd.compare("generate") == 0) {
    auto cfreader = ConfigReader(fp);
    auto pool = cfreader.build_grid();
    print_experiment_pool(pool);

    std::string db_path = "experiments.db";
    create_database(db_path);
    insert_experiments(db_path, pool);
    std::cout << "\nSaved " << pool.size() << " experiments to " << db_path
              << "\n";
  } else if (cmd.compare("update") == 0) {
    if (argc != 5) {
      std::cerr << "Usage: " << argv[0]
                << " <yaml> update \"<config_string>\" <open|running|done>\n";
      exit(1);
    }
    std::string config = argv[3];
    std::string status = argv[4];
    if (status != "open" && status != "running" && status != "done") {
      std::cerr << "Status must be one of: open, running, done\n";
      exit(1);
    }
    update_experiment_status("experiments.db", config, status);
  } else if (cmd.compare("select") == 0) {
    std::size_t n = 1;
    if (argc == 4)
      n = std::stoul(argv[3]);
    auto pool = claim_random_experiments("experiments.db", n);
    if (!pool.empty()) {
      experiment_pool_to_stdout(pool);
    }
  } else if (cmd.compare("experiment-status") == 0) {
    get_db_status("experiments.db");
  }

  else {
    std::cerr << "Unknown command: " << cmd << "\n";
    exit(1);
  }

  return 0;
}
