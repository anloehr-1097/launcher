#include "yaml-cpp/node/detail/iterator_fwd.h"
#include "yaml-cpp/node/node.h"
#include "yaml-cpp/node/parse.h"
#include "yaml-cpp/yaml.h"
#include <cstddef>
#include <filesystem>
#include <iostream>
#include <map>
#include <random>
#include <vector>

// Experiment is just a map
typedef std::map<std::string, std::string> Experiment;
typedef std::vector<Experiment> ExperimentPool;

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

class ExperimentSelector {
  std::mt19937 mt;

public:
  ExperimentSelector(std::size_t seed) { std::mt19937 mt{}; }
  Experiment select(const ExperimentPool &pool) {
    std::uniform_int_distribution<> roll_dice_on_pool{
        0, static_cast<int>(pool.size() - 1)};
    auto num = roll_dice_on_pool(mt);
    return pool[num];
  }
};

int main(int argc, char *argv[]) {

  std::string fpath_candidate =
      "/Users/anlhr/Projects/launcher/sweeper/config.yaml";

  // check if command line arg provided
  if (argc > 1) {
    // for now assume that the argument passed is the file path to yaml
    fpath_candidate = argv[1];
    std::cout << fpath_candidate << std::endl;
  };

  auto fp = std::filesystem::path(fpath_candidate);

  if (!std::filesystem::exists(fp)) {
    std::cerr << "Filepath " << fpath_candidate << " does not exist. Exiting."
              << std::endl;
    exit(1);
  }

  auto cfreader = ConfigReader(fp);
  cfreader.print();
  auto pool = cfreader.build_grid();

  std::cout << "\nExperiment pool (" << pool.size() << " experiments):\n";
  for (std::size_t i = 0; i < pool.size(); ++i) {
    std::cout << "  [" << i << "] ";
    for (const auto &[key, val] : pool[i]) {
      std::cout << key << "=" << val << " ";
    }
    std::cout << "\n";
  }
  ExperimentSelector exp_select{1};
  Experiment exp = exp_select.select(pool);
  std::cout << "Selected Experiment: " << std::endl;
  for (auto [k, v] : exp) {
    std::cout << k << ": " << v << std::endl;
  }

  return 0;
}
