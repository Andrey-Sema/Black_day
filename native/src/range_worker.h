#pragma once

#include <condition_variable>
#include <mutex>
#include <system_error>
#include <thread>

namespace blackday {

// At most one lazily-created helper per world. No Godot Objects, callbacks into the
// engine, or nested waits on the pool that is already running SimWorld.step().
class RangeWorker {
	using Job = void (*)(void *);

	std::mutex mutex_;
	std::condition_variable changed_;
	std::thread thread_;
	Job job_ = nullptr;
	void *data_ = nullptr;
	bool stop_ = false;
	bool unavailable_ = false;

	void work() {
		std::unique_lock<std::mutex> lock(mutex_);
		for (;;) {
			changed_.wait(lock, [&] { return stop_ || job_ != nullptr; });
			if (stop_) {
				return;
			}
			const auto job = job_;
			void *const data = data_;
			lock.unlock();
			job(data);
			lock.lock();
			job_ = nullptr;
			changed_.notify_all();
		}
	}

public:
	~RangeWorker() {
		if (thread_.joinable()) {
			{
				std::lock_guard<std::mutex> lock(mutex_);
				stop_ = true;
			}
			changed_.notify_all();
			thread_.join();
		}
	}

	template <typename Work>
	bool submit(Work &work_fn) {
		if (unavailable_) {
			return false;
		}
		if (!thread_.joinable()) {
			try {
				thread_ = std::thread(&RangeWorker::work, this);
			} catch (const std::system_error &) {
				unavailable_ = true;
				return false;
			}
		}
		{
			std::lock_guard<std::mutex> lock(mutex_);
			job_ = [](void *data) { (*static_cast<Work *>(data))(); };
			data_ = &work_fn;
		}
		changed_.notify_all();
		return true;
	}

	void wait() {
		std::unique_lock<std::mutex> lock(mutex_);
		changed_.wait(lock, [&] { return job_ == nullptr; });
	}
};

} // namespace blackday
