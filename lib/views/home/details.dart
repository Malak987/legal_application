import 'package:flutter/material.dart';

import '../../constants/colors.dart';
import '../../models/lawyer_availability.dart';
import '../../models/product_model.dart';
import '../../services/api_client.dart';
import '../../services/chat_realtime.dart';
import '../../state/session_scope.dart';
import '../messages/chatdetailsscreen.dart';
import '../../widgets/custombtn.dart';
import '../../widgets/detailstext1.dart';
import '../../widgets/detailstext2.dart';
import '../../widgets/user_initials_avatar.dart';
import '../availablitycalendar/avaialblity_calendar.dart';
import '../messages/chat_screen.dart';
import '../reviews/reviews.dart';

/// Lawyer profile and service details backed exclusively by Supabase:
/// public `lawyers` / `public_reviews` PostgREST reads, availability via
/// `rpc_refresh_lawyer_availability` (signed-in) or `availability` (public),
/// and caller-scoped `favorites`. Secondary read failures are surfaced with
/// localized retry actions and are never presented as confirmed empty lists.
class LegalServiceDetailsScreen extends StatefulWidget {
  final Product? lawyer;
  final String? lawyerId;

  const LegalServiceDetailsScreen({super.key, this.lawyer, this.lawyerId});

  @override
  State<LegalServiceDetailsScreen> createState() =>
      _LegalServiceDetailsScreenState();
}

class _LegalServiceDetailsScreenState extends State<LegalServiceDetailsScreen> {
  Product? _lawyer;
  List<Map<String, dynamic>> _reviews = const <Map<String, dynamic>>[];
  List<LawyerAvailability> _availability = const <LawyerAvailability>[];
  String? _favoriteId;
  String? _reviewsError;
  String? _availabilityError;
  String? _favoritesError;
  bool _retryingReviews = false;
  bool _retryingAvailability = false;
  bool _togglingFavorite = false;
  bool _startingChat = false;
  bool _loading = true;
  String? _error;
  bool _initialized = false;

  bool get _isArabic => Localizations.localeOf(context).languageCode == 'ar';

  /// Keeps actionable non-transient server messages; phrases transport and
  /// unexpected failures in the active locale instead of silently faking `[]`.
  String _describeSectionError(
    Object error, {
    required String enFallback,
    required String arFallback,
  }) {
    if (error is ApiException) {
      if (error.statusCode == 0 ||
          (error.isTransient && !error.hasActionableServerMessage)) {
        return _isArabic
            ? 'تعذّر الوصول إلى الخادم. تحقق من الاتصال وأعد المحاولة.'
            : 'Could not reach the server. Check your connection and retry.';
      }
      return error.message;
    }
    return _isArabic ? arFallback : enFallback;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _lawyer = widget.lawyer;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _reviewsError = null;
      _availabilityError = null;
      _favoritesError = null;
    });

    final session = SessionScope.read(context);
    final repo = session.repository;
    var targetId = (widget.lawyerId ?? widget.lawyer?.id ?? '').trim();

    try {
      Product? loaded = widget.lawyer;
      if (targetId.isNotEmpty) {
        final fetched = await repo.fetchLawyer(targetId);
        if (fetched == null) {
          if (!mounted) return;
          setState(() {
            _lawyer = null;
            _reviews = const <Map<String, dynamic>>[];
            _availability = const <LawyerAvailability>[];
            _favoriteId = null;
            _error = 'This lawyer is no longer available.';
            _loading = false;
          });
          return;
        }
        loaded = fetched;
      } else if (loaded == null) {
        final list = await repo.fetchLawyers();
        if (list.isNotEmpty) {
          loaded = list.first;
          targetId = (loaded.id ?? '').trim();
        }
      }

      var reviews = const <Map<String, dynamic>>[];
      var availability = const <LawyerAvailability>[];
      String? favId;
      String? reviewsError;
      String? availabilityError;
      String? favoritesError;

      if (targetId.isNotEmpty) {
        try {
          reviews = await repo.fetchReviews(lawyerId: targetId);
        } catch (error) {
          reviews = const <Map<String, dynamic>>[];
          reviewsError = _describeSectionError(
            error,
            enFallback: 'Could not load reviews. Please try again.',
            arFallback: 'تعذّر تحميل المراجعات. حاول مرة أخرى.',
          );
        }
        try {
          availability = await repo.fetchAvailability(targetId);
        } catch (error) {
          availability = const <LawyerAvailability>[];
          availabilityError = _describeSectionError(
            error,
            enFallback: 'Could not load availability. Please try again.',
            arFallback: 'تعذّر تحميل المواعيد المتاحة. حاول مرة أخرى.',
          );
        }
        if (session.isSignedIn) {
          try {
            final favs = await repo.fetchFavorites(repo.currentUid ?? '');
            for (final row in favs) {
              if (row['lawyerId']?.toString() == targetId) {
                favId = row['id']?.toString();
                break;
              }
            }
          } catch (error) {
            favoritesError = _describeSectionError(
              error,
              enFallback: 'Could not verify favorites. Please try again.',
              arFallback: 'تعذّر التحقق من المفضلة. حاول مرة أخرى.',
            );
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _lawyer = loaded;
        _reviews = reviews;
        _availability = availability;
        _favoriteId = favId;
        _reviewsError = reviewsError;
        _availabilityError = availabilityError;
        _favoritesError = favoritesError;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load lawyer details. Please try again.';
        _loading = false;
      });
    }
  }

  Future<void> _retryReviews() async {
    final lawyerId = (_lawyer?.id ?? widget.lawyerId ?? '').trim();
    if (lawyerId.isEmpty || _retryingReviews) return;
    setState(() {
      _retryingReviews = true;
      _reviewsError = null;
    });
    try {
      final rows = await SessionScope.read(
        context,
      ).repository.fetchReviews(lawyerId: lawyerId);
      if (!mounted) return;
      setState(() => _reviews = rows);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _reviews = const <Map<String, dynamic>>[];
        _reviewsError = _describeSectionError(
          error,
          enFallback: 'Could not load reviews. Please try again.',
          arFallback: 'تعذّر تحميل المراجعات. حاول مرة أخرى.',
        );
      });
    } finally {
      if (mounted) setState(() => _retryingReviews = false);
    }
  }

  Future<void> _retryAvailability() async {
    final lawyerId = (_lawyer?.id ?? widget.lawyerId ?? '').trim();
    if (lawyerId.isEmpty || _retryingAvailability) return;
    setState(() {
      _retryingAvailability = true;
      _availabilityError = null;
    });
    try {
      final rows = await SessionScope.read(
        context,
      ).repository.fetchAvailability(lawyerId);
      if (!mounted) return;
      setState(() => _availability = rows);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _availability = const <LawyerAvailability>[];
        _availabilityError = _describeSectionError(
          error,
          enFallback: 'Could not load availability. Please try again.',
          arFallback: 'تعذّر تحميل المواعيد المتاحة. حاول مرة أخرى.',
        );
      });
    } finally {
      if (mounted) setState(() => _retryingAvailability = false);
    }
  }

  Future<void> _toggleFavorite() async {
    final lawyerId = (_lawyer?.id ?? widget.lawyerId ?? '').trim();
    if (lawyerId.isEmpty || _togglingFavorite) return;

    final session = SessionScope.read(context);
    if (!session.isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in to save favorites.')),
      );
      return;
    }

    setState(() => _togglingFavorite = true);
    final repo = session.repository;
    final messenger = ScaffoldMessenger.of(context);

    try {
      var existingFavId = _favoriteId;
      if ((existingFavId == null || existingFavId.isEmpty) &&
          _favoritesError != null) {
        // Initial favorites read failed: never guess add vs remove. Verify
        // with Supabase first so an existing favorite is removed, not re-added.
        final favs = await repo.fetchFavorites(repo.currentUid ?? '');
        for (final row in favs) {
          if (row['lawyerId']?.toString() == lawyerId) {
            existingFavId = row['id']?.toString();
            break;
          }
        }
        if (mounted) setState(() => _favoritesError = null);
      }
      if (existingFavId != null && existingFavId.isNotEmpty) {
        await repo.removeFavorite(existingFavId);
        if (!mounted) return;
        setState(() => _favoriteId = null);
        messenger.showSnackBar(
          const SnackBar(content: Text('Removed from favorites.')),
        );
      } else {
        var newFavId = await repo.addFavorite(lawyerId);
        if (newFavId == null) {
          // The Supabase RPC may omit the favorite ID in a compatible response;
          // resolve it through the caller-scoped favorite list instead.
          final rows = await repo.fetchFavorites(repo.currentUid ?? '');
          for (final row in rows) {
            if (row['lawyerId']?.toString() == lawyerId) {
              newFavId = row['id']?.toString();
              break;
            }
          }
        }
        if (newFavId == null || newFavId.isEmpty) {
          throw ApiException.invalidResponse(
            'The favorite was saved but its row ID was not returned.',
          );
        }
        if (!mounted) return;
        setState(() => _favoriteId = newFavId);
        messenger.showSnackBar(
          const SnackBar(content: Text('Added to favorites.')),
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _togglingFavorite = false);
    }
  }

  /// Opens (or reuses) the client↔lawyer conversation for this profile.
  /// The server resolves the lawyer's linked account and checks the caller's
  /// role; the client never supplies a user id.
  Future<void> _openChat() async {
    final lawyerId =
        (_lawyer?.id ?? widget.lawyer?.id ?? widget.lawyerId ?? '').trim();
    if (lawyerId.isEmpty || _startingChat) return;
    final session = SessionScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!session.isSignedIn) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Sign in to message a lawyer.')),
      );
      return;
    }
    setState(() => _startingChat = true);
    try {
      final chat = await session.repository.startChatWithLawyer(
        lawyerId: lawyerId,
      );
      final chatId = chat['id']?.toString() ?? '';
      if (chatId.isEmpty) {
        throw ApiException.invalidResponse('The conversation was not created.');
      }
      if (!mounted) return;
      final name = (_lawyer?.name ?? '').trim();
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => ChatDetailsScreen(
                chatId: chatId,
                userName: name.isEmpty ? 'Lawyer' : name,
                realtimeEvents: ChatRealtimeScope.maybeOf(context)?.events,
                enablePolling: true,
              ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Could not open the conversation. Please retry.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _startingChat = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgColor,
      body: SafeArea(child: _buildContent()),
    );
  }

  Widget _buildContent() {
    if (_loading && _lawyer == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null && _lawyer == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 46,
                color: AppColors.text3Color,
              ),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.text2Color),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    final lawyer = _lawyer;
    if (lawyer == null) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14.0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
          const Expanded(
            child: Center(
              child: Text(
                'No lawyer details available.',
                style: TextStyle(color: AppColors.text2Color),
              ),
            ),
          ),
        ],
      );
    }

    final name = lawyer.name.isEmpty ? 'Lawyer' : lawyer.name;
    final specialty =
        (lawyer.specialty ?? '').trim().isEmpty
            ? 'Legal Consultation'
            : lawyer.specialty!.trim();
    final location =
        (lawyer.location ?? '').trim().isEmpty
            ? 'Location not specified'
            : lawyer.location!.trim();
    final price =
        lawyer.price.trim().isEmpty ? 'Contact for pricing' : lawyer.price;
    final rating = lawyer.rating ?? 0.0;
    final experience = (lawyer.experience ?? '').trim();
    final bio = (lawyer.bio ?? '').trim();
    final isFavorited = _favoriteId != null;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              SizedBox(
                width: double.infinity,
                height: 260,
                child: PublicInitialsPortrait(
                  name: name,
                  rawImage: lawyer.imagePath,
                  height: 260,
                ),
              ),
              Positioned(
                top: 15,
                left: 15,
                child: CircleAvatar(
                  backgroundColor: Colors.white,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.black),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ),
              Positioned(
                top: 15,
                right: 15,
                child: CircleAvatar(
                  backgroundColor: Colors.white,
                  child:
                      _togglingFavorite
                          ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                          : IconButton(
                            icon: Icon(
                              isFavorited
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: Colors.redAccent,
                            ),
                            onPressed: _toggleFavorite,
                          ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text1(text1: name, size: 22),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.gavel, color: Colors.blue, size: 18),
                    const SizedBox(width: 6),
                    Text2(text2: specialty),
                    const Spacer(),
                    const Icon(Icons.location_on, color: Colors.red, size: 18),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        location,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.text2Color,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text1(text1: price, size: 20, color: AppColors.buttonColor),
                    const Spacer(),
                    const Icon(Icons.star, color: Colors.amber, size: 20),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text1(
                        text1:
                            _reviewsError != null
                                ? (rating > 0
                                    ? (_isArabic
                                        ? '${rating.toStringAsFixed(1)} (المراجعات غير متاحة)'
                                        : '${rating.toStringAsFixed(1)} (reviews unavailable)')
                                    : (_isArabic
                                        ? 'المراجعات غير متاحة'
                                        : 'Reviews unavailable'))
                                : rating > 0
                                ? '${rating.toStringAsFixed(1)} (${_reviews.length} review${_reviews.length == 1 ? '' : 's'})'
                                : 'New (${_reviews.length} reviews)',
                        size: 15,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 10),
                const Text1(text1: 'About Lawyer', size: 18),
                const SizedBox(height: 6),
                Text2(
                  text2:
                      bio.isNotEmpty
                          ? bio
                          : '$name specializes in $specialty and provides legal consultation and representation.',
                ),
                const SizedBox(height: 14),
                const Text1(text1: 'Details & Availability', size: 18),
                const SizedBox(height: 8),
                if (experience.isNotEmpty)
                  _buildDetailPoint('Experience: $experience'),
                _buildDetailPoint('Specialty: $specialty'),
                _buildDetailPoint('Location: $location'),
                _buildDetailPoint(
                  _availabilityError != null
                      ? (_isArabic
                          ? 'المواعيد المتاحة: تعذّر التحميل'
                          : 'Availability: could not be loaded')
                      : _availability.isEmpty
                      ? 'Availability: Check calendar for open dates'
                      : 'Availability: ${_availability.length} published date(s) open for booking',
                ),
                if (_availabilityError != null)
                  _buildSectionError(
                    key: const ValueKey('availability-section-error'),
                    title:
                        _isArabic
                            ? 'تعذّر تحميل المواعيد المتاحة'
                            : 'Could not load availability',
                    message: _availabilityError!,
                    retrying: _retryingAvailability,
                    onRetry: _retryAvailability,
                    retryLabel:
                        _isArabic
                            ? 'إعادة تحميل المواعيد'
                            : 'Retry availability',
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(
                      child: Text1(text1: 'Client Reviews', size: 18),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: TextButton(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder:
                                  (_) => ReviewsScreen(
                                    lawyerId: lawyer.id,
                                    lawyerName: name,
                                  ),
                            ),
                          );
                          if (mounted) _load();
                        },
                        child: const Text(
                          'See All / Write Review',
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_reviewsError != null)
                  _buildSectionError(
                    key: const ValueKey('reviews-section-error'),
                    title:
                        _isArabic
                            ? 'تعذّر تحميل المراجعات'
                            : 'Could not load reviews',
                    message: _reviewsError!,
                    retrying: _retryingReviews,
                    onRetry: _retryReviews,
                    retryLabel:
                        _isArabic ? 'إعادة تحميل المراجعات' : 'Retry reviews',
                  )
                else if (_reviews.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text2(text2: 'No reviews yet for this lawyer.'),
                  )
                else
                  ..._reviews.take(3).map((r) {
                    final reviewer =
                        (r['userName']?.toString() ?? 'Client').trim();
                    final rRating = (r['rating'] as num?)?.toDouble() ?? 5.0;
                    final comment = (r['comment']?.toString() ?? '').trim();
                    return Card(
                      color: Colors.white,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text1(text1: reviewer, size: 14),
                            Row(
                              children: [
                                const Icon(
                                  Icons.star,
                                  color: Colors.amber,
                                  size: 16,
                                ),
                                const SizedBox(width: 4),
                                Text(rRating.toStringAsFixed(1)),
                              ],
                            ),
                          ],
                        ),
                        subtitle:
                            comment.isEmpty
                                ? null
                                : Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text2(text2: comment),
                                ),
                      ),
                    );
                  }),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _startingChat ? null : _openChat,
                        icon:
                            _startingChat
                                ? const SizedBox(
                                  height: 16,
                                  width: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                                : const Icon(Icons.chat_bubble_outline),
                        label: const Text('Message lawyer'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: CustomButton(
                        text: 'Book Appointment',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder:
                                  (_) => AvailabilityCalendarScheduleScreen(
                                    lawyerId: lawyer.id,
                                    lawyerName: name,
                                  ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed:
                        () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const ChatScreen()),
                        ),
                    icon: const Icon(Icons.forum_outlined, size: 18),
                    label: const Text('View all conversations'),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Inline failure card for one secondary section (reviews or availability).
  /// Shown ONLY when Supabase failed; never used for a confirmed empty list.
  Widget _buildSectionError({
    required Key key,
    required String title,
    required String message,
    required bool retrying,
    required VoidCallback onRetry,
    required String retryLabel,
  }) {
    return Container(
      key: key,
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline, size: 18, color: Colors.red.shade700),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: Colors.red.shade800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            message,
            style: const TextStyle(fontSize: 13, color: AppColors.text2Color),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: retrying ? null : onRetry,
              icon:
                  retrying
                      ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : const Icon(Icons.refresh, size: 18),
              label: Text(retryLabel),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailPoint(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle,
            color: AppColors.buttonColor,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text2(text2: text)),
        ],
      ),
    );
  }
}
