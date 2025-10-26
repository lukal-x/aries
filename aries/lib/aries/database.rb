require "csv"
require "erb"
require "fileutils"
require "json"

module Aries

  class Trie
    attr_accessor :tree

    def initialize
      @tree = []
    end

    def maker charlist, index, setter, trie
      if index == (charlist.length)
        return trie
      end

      exists = trie.filter {|n| n.first == charlist[index] }.first

      node = (! exists) ? [
        charlist[index], # symbol,
        [], # items
      ] : exists

      node[1] = maker charlist, index + 1, setter, node[1]

      if setter && index == (charlist.length - 1)
        node[2] = setter.call node[2]
      end

      if ! exists
        trie << node
      end

      return trie
    end

    def fact value, setter, trie
      chars = value.to_s.chars
      maker chars, 0, setter, trie
    end

    def refresh path
      puts "Refreshing trie..."
      a = Time.now.to_f
      File.readlines(path).each_with_index do |row, idx|
        if 1 > idx
          next
        end

        entity, attribute, value, timestmap, added = CSV.parse_line row
        added = added == 'true'
        
        @tree = fact "id_#{entity}", lambda { |leaf| (leaf or []) + [idx] }, @tree

        if 1 < value.to_s.length && value.to_s.length < 30
          setter = added ? lambda { |leaf| (leaf or []) + [entity] } : lambda { |leaf| (leaf or []) - [entity] }
          @tree = fact "kv_#{attribute}_#{value}", setter, @tree
          @tree = fact "v_#{value}", setter, @tree
        end
      end
      b = Time.now.to_f
      puts "Took #{b - a}"
      puts "Trie refreshed!"
    end

    def find trie, path, index = 0
      if index == path.length - 1
        return trie.first.last
      end

      node = trie.filter { |n| path[index].casecmp(n.first) == 0 }.first

      if ! node
        return nil
      end

      return find(node[1], path, index + 1)
    end

    def ready?
      return true
    end

    def locations entity
      find @tree, "id_#{entity}"
    end

    def seek criteria, all = true
      hits = []

      criteria.each do |k, v|
        if v.is_a?(Symbol) && v.to_s.end_with?("?")
          sequence = "kv_#{k}"
          hit = find(@tree, sequence).flatten.last

          if hit
            hits += [hit]
          end
          next
        end

        sequence = "kv_#{k}_#{v}"
        hit = find @tree, sequence

        if ! hit
          sequence = "v_#{v}"
          hit = find @tree, sequence
        end
          
        if hit
          hits += hit
        end
      end

      return hits
    end
  end

  class Database

    attr_reader :headers, :path

    attr_accessor :used_at

    # @version ?
    def initialize path_part, name = nil
      path = File.join(Dir.home, "Databases/aries", path_part)
      FileUtils.mkdir_p path

      name = "db" unless name

      @headers = ['entity', 'attribute', 'value', 'timestamp', 'added']
      @path = File.join path, "#{name}.csv"
      @trie = Trie.new

      if ! File.exists? @path
        CSV.open @path, "w" do |fh|
          fh << @headers
        end
      end

      @trie.refresh @path
    end

    # @brief   appends to database
    # @version ?
    #
    # @todo    append to file instead of loading a CSV object?
    def append entity, attribute, value, added = true
      idx = (File.foreach(@path).inject(0) { |c, ln| c+1 })

      CSV.open @path, "ab" do |fh|
        # obviously this should be within some Trie method

        @trie.tree = @trie.fact "id_#{entity}", lambda { |leaf| (leaf or []) << idx }, @trie.tree

        if 1 < value.to_s.length && value.to_s.length < 30
          setter = added ? lambda { |leaf| (leaf or []) + [entity] } : lambda { |leaf| (leaf or []) - [entity] }
          @trie.tree = @trie.fact "kv_#{attribute}_#{value}", setter, @trie.tree
          @trie.tree = @trie.fact "v_#{value}", setter, @trie.tree
        end

        time = Time.now.to_i
        fh << [entity, attribute, value, time, added]
      end
    end

    # @version ?
    def add eav
      append eav['entity'], eav['attribute'], eav['value']
    end

    def readline position
      line = nil
      File.open(@path, 'r') do |f|
        position.to_i.times { f.gets }
        line = f.gets
      end
      
      return line
    end

    # @version ?
    def get entity_id, merged = true
      raise if ! entity_id.is_a? String
      
      created = updated = 0
      rows = @trie.locations(entity_id)

      facts = []
      state = {}

      File.readlines(@path).each_with_index do |row, idx|
        if 1 > idx
          next
        end

        if ! rows.empty?
          if ! rows.include? idx
            next
          end
        end

        parts = CSV.parse_line row

        facts.push parts
        
        entity, attribute, value, timestamp, added = parts

        if entity == entity_id
          added = JSON.parse added

          state[attribute] = added ? value : nil
          created = [created, timestamp.to_i].min
          updated = [updated, timestamp.to_i].max
        end

      end

      state['created'] = created
      state['updated'] = updated
      state['entity']  = entity_id

      if merged
        return state
      else
        return facts
      end
    end

    def facts entity_id
      raise if ! entity_id.is_a? String
      result = get entity_id, false

      raise if ! result.is_a? Array
      result
    end

    def matching record, criteria

      matches = {}

      criteria.keys.each do |k|
        v = criteria[k]

        if k == "$check"
          matches[k] = ERB.new(criteria[k]).result(binding) # @todo - this does not work
        end

        val = record[k]
        matches[k] = val == v

        # pp e: entity, q: criteria, curr: {k: k, v: v}, db: val, eq: val == v
      end

      return matches.values.all?
    end

    # @version ?
    def query criteria, all = true
      while ! @trie.ready?
        puts "Waiting for trie..."
        sleep 1
      end

      x = @trie.seek(criteria).uniq.map {|e| get(e)}.filter { |record| matching(record, criteria) }.map { |e| e.transform_keys(&:to_sym) }

      if ! all
        return [x.first]
      end

      return x
    end

    # @version ?
    def find criteria
      query criteria
    end

    # @version ?
    def first criteria
      matches = query criteria, false
      if 1 > matches.length
        return nil
      end

      matches.first
    end

    # @version ?
    def last criteria
      matches = query criteria, false
      if 1 > matches.length
        return nil
      end

      matches.last
    end

    #
    # datalog
    #

    def is_var? e
      e.is_a?(Symbol) && e.to_s.end_with?("?")
    end

    def verify fact, clause
      x = []
      clause.each_with_index do |pos, idx|
        if is_var? pos
          next
        end
        
        x.push(pos.to_s.casecmp(fact[idx]) == 0)
      end
      
      x.all?
    end
    
    def getvars clause
      raise if clause.is_a? NilClass
      
      vars = {}
      clause.each_with_index do |var, idx|
        if ! is_var?(var)
          next
        end
        
        if ! vars.keys.include?(var)
          vars[var] = idx
        end
      end

      vars
    end
      
    def recur clauses, returns, vals = {} 
      # take the clause
      nxt = clauses.slice! 0, 1
      clause = nxt.first

      # scan clause for variables
      vars = getvars clause

      # build seek criteria
      e, a, v = clause
      criteria = {a.to_s => v}

      # set values from facts
      entities = @trie.seek(criteria).each do |entity|
        # has entity in clause, skip non-matching hits
        if ! clause.first.is_a? Symbol
          if clause.first != entity
            next
          end
        end
        
        fact = facts(entity).select { |f| verify f, clause }.last
        
        if ! vals.include? entity
          vals[entity] = {}
        end

        vars.each do |var, idx|
          vals[entity][var] = fact[idx]
        end
      end

      # no recursion, return results
      if clauses.empty?
        return vals.map do |entity, data|
          data.select do |k, v|
            returns.include? k
          end.values
        end
      end

      # recursion, for each entity found at 1st level update clauses from vals then query again
      entities.map do |entity|

        # update clauses
        clauses.each_with_index do |_, idx|
          clauses[idx] = clauses[idx].map do |k|
            vals[entity].include?(k) ? vals[entity][k] : k
          end
        end

        recur(clauses, returns, {entity => vals[entity]}).flatten
      end
    end

    def datalog query
      assign = query.keys.include? :keys

      returns = query[:find].filter(&method(:is_var?))
      clauses = query[:where].first.is_a?(Array) ? query[:where] : [query[:where]]

      recur(clauses, returns).map do |e|
        res = {}
        if assign
          e.each_with_index.map do |v, i|
            k = query[:keys][i]
            res[k] = v
          end
        end

        res.empty? ? e : res
      end
    end
  end
end
